import { createHmac, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import type { Database } from './database.js';
import { ApiError } from './errors.js';

// Codes that prove that somebody can read the emails sent to an address.

export type CodePurpose = 'confirm_email' | 'reset_password';

const LIFETIME = "interval '1 hour'";
const MAX_WRONG_TRIES = 5;
const MAX_PER_HOUR = 5;
const MINUTE_MS = 60 * 1000;
const HOUR_MS = 60 * MINUTE_MS;

const CODE = 'Enter the 8 digits from the email';
export const codeText = z
  .string(CODE)
  .transform((text) => text.replace(/[\s-]/g, ''))
  .pipe(z.string().regex(/^\d{8}$/, CODE));

/** Always the same for the same row, so a repeated email has the same code. */
export function codeFor(secret: string, id: string): string {
  const number = createHmac('sha256', secret).update(`account code ${id}`).digest().readUIntBE(0, 6);
  return String(number % 1e8).padStart(8, '0');
}

/**
 * Saves a new code and the email that brings it. Returns 0, or how many seconds to wait when
 * there were too many. Only call after lockUser.
 */
export async function requestCode(db: Database, userId: string, purpose: CodePurpose, time: Date): Promise<number> {
  const { rows } = await db.query<{ createdAt: Date }>(
    `SELECT created_at AS "createdAt" FROM account_codes
     WHERE user_id = $1 AND purpose = $2 AND created_at > $3::timestamptz - interval '1 hour' ORDER BY created_at DESC`,
    [userId, purpose, time.toISOString()],
  );
  const waitMs = Math.max(
    rows[0] ? rows[0].createdAt.getTime() + MINUTE_MS - time.getTime() : 0,
    rows.length >= MAX_PER_HOUR ? rows[MAX_PER_HOUR - 1]!.createdAt.getTime() + HOUR_MS - time.getTime() : 0,
  );
  if (waitMs > 0) return Math.ceil(waitMs / 1000);

  await db.query('DELETE FROM account_codes WHERE user_id = $1 AND purpose = $2 AND expires_at <= $3', [
    userId, purpose, time.toISOString(),
  ]);
  await db.query(
    `WITH code AS (
       INSERT INTO account_codes (user_id, purpose, created_at, expires_at)
       VALUES ($1, $2, $3, $3::timestamptz + ${LIFETIME}) RETURNING *
     )
     INSERT INTO emails (code_id, kind, created_at, next_try_at, expires_at)
     SELECT id, purpose, created_at, created_at, expires_at FROM code`,
    [userId, purpose, time.toISOString()],
  );
  return 0;
}

/**
 * Whether this is one of the codes that still work. If so, all of them are used up. If not, it
 * counts as a wrong try, so do not undo the transaction. Only call after lockUser.
 */
export async function useCode(
  db: Database, userId: string, purpose: CodePurpose, code: string, secret: string, time: Date,
): Promise<boolean> {
  const { rows } = await db.query<{ id: string }>(
    'SELECT id FROM account_codes WHERE user_id = $1 AND purpose = $2 AND expires_at > $3 AND wrong_tries < $4',
    [userId, purpose, time.toISOString(), MAX_WRONG_TRIES],
  );
  const isRight = rows.some(({ id }) => timingSafeEqual(Buffer.from(codeFor(secret, id)), Buffer.from(code)));
  if (isRight) await dropCodes(db, userId, purpose);
  else {
    await db.query('UPDATE account_codes SET wrong_tries = wrong_tries + 1 WHERE user_id = $1 AND purpose = $2', [
      userId, purpose,
    ]);
  }
  return isRight;
}

/** Also drops the emails that are still waiting to bring them. */
export const dropCodes = (db: Database, userId: string, purpose: CodePurpose) =>
  db.query('DELETE FROM account_codes WHERE user_id = $1 AND purpose = $2', [userId, purpose]);

export function wrongCode(): ApiError {
  const message = 'This code is wrong, or too old. Check it, or ask for a new one';
  return new ApiError('INVALID_INPUT', { message, fields: { code: message } });
}
