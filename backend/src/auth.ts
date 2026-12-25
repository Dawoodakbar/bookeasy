import { Router, type Request, type RequestHandler, type Response } from 'express';
import jwt from 'jsonwebtoken';
import { DatabaseError, type Pool } from 'pg';
import { z } from 'zod';
import { ApiError, forbidden, unauthorized } from './errors.js';
import { checkPassword, hashPassword } from './passwords.js';
import { nameText, parseBody } from './validation.js';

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

function readUserId(token: string, secret: string): string | undefined {
  try {
    const payload = jwt.verify(token, secret, { algorithms: ['HS256'], issuer: ISSUER });
    return typeof payload === 'string' ? undefined : payload.sub;
  } catch {
    return undefined;
  }
}

/** Rejects requests without a valid token. Later handlers get the user from currentUser(res). */
export function requireUser(pool: Pool, jwtSecret: string): RequestHandler {
  return async (req: Request, res: Response, next) => {
    const token = /^Bearer (\S+)$/i.exec(req.get('authorization') ?? '')?.[1];
    const userId = token && readUserId(token, jwtSecret);
    if (!userId) throw unauthorized('Please log in');
    // Read from the database each time, so deleted users and changed roles take effect at once.
    const { rows } = await pool.query<User>('SELECT id, name, email, role FROM users WHERE id = $1', [userId]);
    if (!rows[0]) throw unauthorized('Please log in');
    res.locals.user = rows[0];
    next();
  };
}

export const currentUser = (res: Response): User => res.locals.user as User;

/** Use after requireUser. */
export const requireOwner: RequestHandler = (_req, res, next) => {
  if (currentUser(res).role !== 'owner') throw forbidden('Only business owners can do this');
  next();
};

export function authRoutes(pool: Pool, jwtSecret: string): Router {
  const router = Router();

  router.post('/signup', async (req, res) => {
    const input = parseBody(signupBody, req.body);
    const passwordHash = await hashPassword(input.password);
    const user = await insertUser(pool, input, passwordHash);
    res.status(201).json({ token: createToken(user.id, jwtSecret), user });
  });

  router.post('/login', async (req, res) => {
    const input = parseBody(loginBody, req.body);
    const { rows } = await pool.query<User & { password_hash: string }>(
      'SELECT id, name, email, role, password_hash FROM users WHERE lower(email) = lower($1)',
      [input.email],
    );
    const row = rows[0];
    const matches = await checkPassword(row?.password_hash, input.password);
    if (!row || !matches) throw unauthorized('Wrong email or password');
    const user: User = { id: row.id, name: row.name, email: row.email, role: row.role };
    res.json({ token: createToken(user.id, jwtSecret), user });
  });

  return router;
}

async function insertUser(pool: Pool, input: Omit<User, 'id'>, passwordHash: string): Promise<User> {
  try {
    const { rows } = await pool.query<User>(
      `INSERT INTO users (name, email, password_hash, role) VALUES ($1, $2, $3, $4)
       RETURNING id, name, email, role`,
      [input.name, input.email, passwordHash, input.role],
    );
    return rows[0]!;
  } catch (err) {
    // The unique index decides, so two sign ups at the same moment cannot both succeed.
    if (err instanceof DatabaseError && err.constraint === 'users_email_unique') {
      throw new ApiError(409, 'EMAIL_TAKEN', 'An account with this email already exists');
    }
    throw err;
  }
}
