import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { codeText, dropCodes, requestCode, useCode, wrongCode } from './accountCodes.js';
import { currentUser, endSessions, USER_COLUMNS, type User } from './auth.js';
import { inTransaction, lockUser, type Database } from './database.js';
import { ApiError } from './errors.js';
import { isUpcoming } from './limits.js';
import { checkPassword } from './passwords.js';
import { parseInput } from './validation.js';

const confirmBody = z.object({ code: codeText });
const deleteBody = z.object({ password: z.string('Password is required').min(1, 'Password is required') });

/** What people do with their own account. Mount it behind requireUser. */
export function accountRoutes(pool: Pool, jwtSecret: string, now: () => Date): Router {
  const router = Router();

  router.post('/email-code', async (_req, res) => {
    const { id } = currentUser(res);
    const wait = await inTransaction(pool, async (db) => {
      await lockUser(db, id);
      return (await findUser(db, id)).emailConfirmed ? 0 : requestCode(db, id, 'confirm_email', now());
    });
    if (wait > 0) {
      res.set('Retry-After', String(wait));
      throw new ApiError('RATE_LIMITED', { message: 'We have just sent a code. Please wait before asking for another' });
    }
    res.status(204).end();
  });

  router.post('/confirm-email', async (req, res) => {
    const { code } = await parseInput(confirmBody, req.body);
    const { id } = currentUser(res);
    const user = await inTransaction(pool, async (db) => {
      await lockUser(db, id);
      const time = now();
      const found = await findUser(db, id);
      if (found.emailConfirmed) return found;
      if (!(await useCode(db, id, 'confirm_email', code, jwtSecret, time))) return null;
      await db.query('UPDATE users SET email_confirmed_at = $2 WHERE id = $1', [id, time.toISOString()]);
      return { ...found, emailConfirmed: true };
    });
    if (!user) throw wrongCode();
    res.json({ user });
  });

  router.post('/log-out-everywhere', async (_req, res) => {
    const { id } = currentUser(res);
    await inTransaction(pool, (db) => endSessions(db, id));
    res.status(204).end();
  });

  router.post('/delete', async (req, res) => {
    const { password } = await parseInput(deleteBody, req.body);
    const { id } = currentUser(res);
    const { rows } = await pool.query<{ password_hash: string | null }>('SELECT password_hash FROM users WHERE id = $1', [id]);
    if (!(await checkPassword(rows[0]?.password_hash ?? undefined, password))) {
      const message = 'This is not your password';
      throw new ApiError('INVALID_INPUT', { message, fields: { password: message } });
    }
    await inTransaction(pool, (db) => deleteAccount(db, id, now));
    res.status(204).end();
  });

  return router;
}

async function findUser(db: Database, id: string): Promise<User> {
  const { rows } = await db.query<User>(`SELECT ${USER_COLUMNS} FROM users WHERE id = $1`, [id]);
  return rows[0]!;
}

/** Erases the person, and keeps what belongs to others too: appointments, and numbers in the stats. */
async function deleteAccount(db: Database, id: string, now: () => Date): Promise<void> {
  await lockUser(db, id); // Nobody can book for this customer now.
  const { rows } = await db.query<{ id: string }>('SELECT id FROM businesses WHERE owner_id = $1 FOR NO KEY UPDATE', [id]);
  const practiceId = rows[0]?.id ?? null; // Nor at this practice.
  const time = now().toISOString();

  const upcoming = await db.query(
    `SELECT 1 FROM appointments JOIN staff ON staff.id = staff_id
     WHERE (customer_id = $1 OR business_id = $2) AND ${isUpcoming('$3')} LIMIT 1`,
    [id, practiceId, time],
  );
  if (upcoming.rowCount) throw new ApiError('HAS_APPOINTMENTS');

  if (practiceId) {
    const staff = '(SELECT id FROM staff WHERE business_id = $1)';
    await db.query(`DELETE FROM working_hours WHERE staff_id IN ${staff}`, [practiceId]);
    await db.query(`DELETE FROM time_off WHERE staff_id IN ${staff}`, [practiceId]);
    await db.query(
      `UPDATE appointments SET guest_name = 'Deleted guest', guest_phone = NULL
       WHERE customer_id IS NULL AND staff_id IN ${staff}`,
      [practiceId],
    );
    for (const table of ['staff', 'services']) {
      await db.query(`UPDATE ${table} SET archived_at = $2 WHERE business_id = $1 AND archived_at IS NULL`, [practiceId, time]);
    }
  }
  await dropCodes(db, id, 'confirm_email');
  await dropCodes(db, id, 'reset_password');
  await db.query(
    `UPDATE users SET deleted_at = $2, name = 'Deleted ' || role, email = NULL, password_hash = NULL,
       email_confirmed_at = NULL
     WHERE id = $1`,
    [id, time],
  );
}
