import { Router, type Request, type RequestHandler, type Response } from 'express';
import jwt from 'jsonwebtoken';
import type { Pool } from 'pg';
import { z } from 'zod';
import { write } from './database.js';
import { ApiError } from './errors.js';
import { checkPassword, hashPassword } from './passwords.js';
import { nameText, parseInput } from './validation.js';

export interface User {
  id: string;
  name: string;
  email: string;
  role: 'customer' | 'owner';
}

const TOKEN_LIFETIME = '7d';
const ISSUER = 'bookeasy';

const email = z
  .string('Email is required')
  .trim()
  .toLowerCase()
  .max(254, 'Email is too long')
  .pipe(z.email('Enter a valid email address'));

const signupBody = z.object({
  name: nameText,
  email,
  password: z
    .string('Password is required')
    .min(8, 'Password must be at least 8 characters')
    .max(256, 'Password must be at most 256 characters'),
  role: z.enum(['customer', 'owner'], 'Role must be customer or owner'),
});

const loginBody = z.object({
  email,
  password: z.string('Password is required').min(1, 'Password is required'),
});

export function createToken(userId: string, secret: string): string {
  return jwt.sign({}, secret, {
    algorithm: 'HS256',
    subject: userId,
    issuer: ISSUER,
    expiresIn: TOKEN_LIFETIME,
  });
}

function readUserId(token: string, secret: string): string {
  try {
    const payload = jwt.verify(token, secret, { algorithms: ['HS256'], issuer: ISSUER });
    if (typeof payload !== 'string' && payload.sub) return payload.sub;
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
    const userId = readUserId(token, jwtSecret);
    // Read from the database each time, so deleted users and changed roles take effect at once.
    const { rows } = await pool.query<User>('SELECT id, name, email, role FROM users WHERE id = $1', [userId]);
    if (!rows[0]) throw new ApiError('LOGIN_REQUIRED');
    res.locals.user = rows[0];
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

export function authRoutes(pool: Pool, jwtSecret: string): Router {
  const router = Router();

  router.post('/signup', async (req, res) => {
    const input = await parseInput(signupBody, req.body);
    const passwordHash = await hashPassword(input.password);
    const user = await insertUser(pool, input, passwordHash);
    res.status(201).json({ token: createToken(user.id, jwtSecret), user });
  });

  router.post('/login', async (req, res) => {
    const input = await parseInput(loginBody, req.body);
    const { rows } = await pool.query<User & { password_hash: string }>(
      'SELECT id, name, email, role, password_hash FROM users WHERE lower(email) = lower($1)',
      [input.email],
    );
    const row = rows[0];
    const matches = await checkPassword(row?.password_hash, input.password);
    if (!row || !matches) throw new ApiError('WRONG_LOGIN');
    const user: User = { id: row.id, name: row.name, email: row.email, role: row.role };
    res.json({ token: createToken(user.id, jwtSecret), user });
  });

  return router;
}

async function insertUser(pool: Pool, input: Omit<User, 'id'>, passwordHash: string): Promise<User> {
  // The unique index on email decides, so two sign ups at the same moment cannot both succeed.
  // RULE_ERRORS turns that into EMAIL_TAKEN.
  const { rows } = await write<User>(
    pool,
    `INSERT INTO users (name, email, password_hash, role) VALUES ($1, $2, $3, $4)
     RETURNING id, name, email, role`,
    [input.name, input.email, passwordHash, input.role],
  );
  return rows[0]!;
}
