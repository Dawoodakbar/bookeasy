import { Router, type Request, type RequestHandler, type Response } from 'express';
import jwt from 'jsonwebtoken';
import type { Pool } from 'pg';
import { z } from 'zod';
import { codeText, dropCodes, requestCode, useCode, wrongCode } from './accountCodes.js';
import { inTransaction, type Database } from './database.js';
import { ApiError } from './errors.js';
import { checkPassword, hashPassword } from './passwords.js';
import { nameText, parseInput } from './validation.js';

export interface User {
  id: string;
  name: string;
  email: string;
  role: 'customer' | 'owner';
  emailConfirmed: boolean;
}

/** For SELECT and RETURNING on the users table: everything the app may know about its user. */
export const USER_COLUMNS = 'id, name, email, role, email_confirmed_at IS NOT NULL AS "emailConfirmed"';

/** With the number that a token needs. It is only for the server. */
interface Account extends User {
  sessionVersion: number;
}
const ACCOUNT_COLUMNS = `${USER_COLUMNS}, session_version AS "sessionVersion"`;

const TOKEN_LIFETIME = '7d';
const ISSUER = 'bookeasy';

const email = z
  .string('Email is required')
  .trim()
  .toLowerCase()
  .max(254, 'Email is too long')
  .pipe(z.email('Enter a valid email address'));

const newPassword = z
  .string('Password is required')
  .min(8, 'Password must be at least 8 characters')
  .max(256, 'Password must be at most 256 characters');

const signupBody = z.object({
  name: nameText,
  email,
  password: newPassword,
  role: z.enum(['customer', 'owner'], 'Role must be customer or owner'),
});

const loginBody = z.object({
  email,
  password: z.string('Password is required').min(1, 'Password is required'),
});

const forgotBody = z.object({ email });
const resetBody = z.object({ email, code: codeText, password: newPassword });

export function createToken(userId: string, secret: string, sessionVersion = 1): string {
  return jwt.sign({ version: sessionVersion }, secret, {
    algorithm: 'HS256',
    subject: userId,
    issuer: ISSUER,
    expiresIn: TOKEN_LIFETIME,
  });
}

function readToken(token: string, secret: string): { userId: string; version: unknown } {
  try {
    const payload = jwt.verify(token, secret, { algorithms: ['HS256'], issuer: ISSUER });
    if (typeof payload !== 'string' && payload.sub) return { userId: payload.sub, version: payload.version };
  } catch (err) {
    // The library checks the signature first, so a forged token never counts as expired.
    if (err instanceof jwt.TokenExpiredError) throw new ApiError('SESSION_EXPIRED');
  }
  throw new ApiError('LOGIN_REQUIRED');
}

/** Rejects requests without a valid token. Later handlers get the user from currentUser(res). */
export function requireUser(pool: Pool, jwtSecret: string): RequestHandler {
  return async (req: Request, res: Response, next) => {
    const token = /^Bearer (\S+)$/i.exec(req.get('authorization') ?? '')?.[1];
    if (!token) throw new ApiError('LOGIN_REQUIRED');
    const { userId, version } = readToken(token, jwtSecret);
    // Read from the database each time, so deleted users and changed roles take effect at once.
    const { rows } = await pool.query<Account>(
      `SELECT ${ACCOUNT_COLUMNS} FROM users WHERE id = $1 AND deleted_at IS NULL`,
      [userId],
    );
    if (!rows[0]) throw new ApiError('LOGIN_REQUIRED');
    const { sessionVersion, ...user } = rows[0];
    if (version !== sessionVersion) throw new ApiError('SESSION_EXPIRED');
    res.locals.user = user;
    next();
  };
}

export const currentUser = (res: Response): User => res.locals.user as User;

/** Use after requireUser. */
export const requireOwner: RequestHandler = (_req, res, next) => {
  if (currentUser(res).role !== 'owner') throw new ApiError('OWNERS_ONLY');
  next();
};

/** Use after requireUser. */
export const requireCustomer: RequestHandler = (_req, res, next) => {
  if (currentUser(res).role !== 'customer') throw new ApiError('CUSTOMERS_ONLY');
  next();
};

/** Makes every token of this user useless, and returns the number for new ones. */
export async function endSessions(db: Database, userId: string): Promise<number> {
  const { rows } = await db.query<{ version: number }>(
    'UPDATE users SET session_version = session_version + 1 WHERE id = $1 RETURNING session_version AS version',
    [userId],
  );
  return rows[0]!.version;
}

export function authRoutes(pool: Pool, jwtSecret: string, now: () => Date): Router {
  const router = Router();
  const logIn = ({ sessionVersion, ...user }: Account) => ({ token: createToken(user.id, jwtSecret, sessionVersion), user });

  router.post('/signup', async (req, res) => {
    const input = await parseInput(signupBody, req.body);
    const passwordHash = await hashPassword(input.password);
    const account = await inTransaction(pool, async (db) => {
      const created = await insertUser(db, input, passwordHash);
      await requestCode(db, created.id, 'confirm_email', now());
      return created;
    });
    res.status(201).json(logIn(account));
  });

  router.post('/login', async (req, res) => {
    const input = await parseInput(loginBody, req.body);
    const { rows } = await pool.query<Account & { password_hash: string }>(
      `SELECT ${ACCOUNT_COLUMNS}, password_hash FROM users WHERE lower(email) = lower($1)`,
      [input.email],
    );
    const row = rows[0];
    const matches = await checkPassword(row?.password_hash, input.password);
    if (!row || !matches) throw new ApiError('WRONG_LOGIN');
    const { password_hash: _, ...account } = row;
    res.json(logIn(account));
  });

  // The same answer for everybody, also after too many codes.
  router.post('/forgot-password', async (req, res) => {
    const input = await parseInput(forgotBody, req.body);
    await inTransaction(pool, async (db) => {
      const userId = await lockByEmail(db, input.email);
      if (userId) await requestCode(db, userId, 'reset_password', now());
    });
    res.status(204).end();
  });

  router.post('/reset-password', async (req, res) => {
    const input = await parseInput(resetBody, req.body);
    const passwordHash = await hashPassword(input.password); // Before looking, so it always takes as long.
    const account = await inTransaction(pool, async (db) => {
      const userId = await lockByEmail(db, input.email);
      if (!userId) return null;
      const time = now();
      if (!(await useCode(db, userId, 'reset_password', input.code, jwtSecret, time))) return null;
      await dropCodes(db, userId, 'confirm_email');
      await endSessions(db, userId);
      const { rows } = await db.query<Account>(
        `UPDATE users SET password_hash = $2, email_confirmed_at = coalesce(email_confirmed_at, $3)
         WHERE id = $1 RETURNING ${ACCOUNT_COLUMNS}`,
        [userId, passwordHash, time.toISOString()],
      );
      return rows[0]!;
    });
    if (!account) throw wrongCode();
    res.json(logIn(account));
  });

  return router;
}

/** Like lockUser, for somebody who is not logged in. */
async function lockByEmail(db: Database, address: string): Promise<string | undefined> {
  const { rows } = await db.query<{ id: string }>(
    'SELECT id FROM users WHERE lower(email) = lower($1) FOR NO KEY UPDATE',
    [address],
  );
  return rows[0]?.id;
}

async function insertUser(db: Database, input: z.infer<typeof signupBody>, passwordHash: string): Promise<Account> {
  // The unique index on email decides, so two sign ups at the same moment cannot both succeed.
  // RULE_ERRORS turns that into EMAIL_TAKEN.
  const { rows } = await db.query<Account>(
    `INSERT INTO users (name, email, password_hash, role) VALUES ($1, $2, $3, $4)
     RETURNING ${ACCOUNT_COLUMNS}`,
    [input.name, input.email, passwordHash, input.role],
  );
  return rows[0]!;
}
