import type { Pool } from 'pg';
import { codeFor, type CodePurpose } from './accountCodes.js';
import { moment, type BookedTime } from './appointmentChanges.js';
import { inTransaction, write, type Database } from './database.js';
import { writeCodeEmail, writeEmail, type EmailFacts } from './emailTexts.js';
import { logLine, type Log } from './log.js';
import type { SendMail } from './mailer.js';

// Emails wait in the table `emails`. This file puts those about appointments in, and sends all.

const MINUTE = "interval '1 minute'";
/** Long enough for the slowest try. A try that takes longer has crashed. */
const TRY_MINUTES = 10;
const MAX_WAIT_MINUTES = 30;

/** What the customer last heard about, if the email about an earlier move is still waiting. */
async function takeWaitingMove(db: Database, now: BookedTime) {
  const { rows } = await db.query<{ startsAt: Date; oldStartsAt: Date; oldStaffId: string }>(
    `DELETE FROM emails WHERE appointment_id = $1 AND kind = 'moved' AND status = 'waiting'
     RETURNING starts_at AS "startsAt", old_starts_at AS "oldStartsAt", old_staff_id AS "oldStaffId"`,
    [now.id],
  );
  // Otherwise the customer moved it themselves since, and knows.
  const waiting = rows.find((row) => row.startsAt.getTime() === Date.parse(now.startsAt));
  return waiting
    ? { startsAt: waiting.oldStartsAt, staffId: waiting.oldStaffId }
    : { startsAt: new Date(now.startsAt), staffId: now.staff.id };
}

/** Tells the customer that the owner moved it. Call it in the transaction of the move. */
export async function queueMoved(db: Database, old: BookedTime, moved: BookedTime, time: Date): Promise<void> {
  const known = await takeWaitingMove(db, old);
  const startsAt = new Date(moved.startsAt);
  const isSame = known.startsAt.getTime() === startsAt.getTime() && known.staffId === moved.staff.id;
  if (isSame || startsAt <= time) return;
  await queue(db, moved, 'moved', startsAt, time, known);
}

/** Tells the customer that the owner cancelled it, if it was still to come. */
export async function queueCancelled(db: Database, old: BookedTime, time: Date): Promise<void> {
  const known = await takeWaitingMove(db, old);
  if (new Date(old.startsAt) <= time) return;
  await queue(db, old, 'cancelled', known.startsAt, time);
}

/** Does nothing for a guest, or a customer who has not confirmed their email. */
const queue = (
  db: Database,
  appointment: BookedTime,
  kind: 'moved' | 'cancelled',
  startsAt: Date,
  time: Date,
  before?: { startsAt: Date; staffId: string },
) =>
  db.query(
    `INSERT INTO emails (appointment_id, kind, starts_at, old_starts_at, old_staff_id, created_at, next_try_at, expires_at)
     SELECT appointments.id, $2, $3, $4, $5, $6, $6, least($6::timestamptz + interval '2 days', $7)
     FROM appointments JOIN users ON users.id = customer_id
     WHERE appointments.id = $1 AND email_confirmed_at IS NOT NULL`,
    [
      appointment.id, kind, startsAt.toISOString(), before?.startsAt.toISOString() ?? null, before?.staffId ?? null,
      time.toISOString(), appointment.startsAt,
    ],
  );

/**
 * Adds the reminders whose moment has come. After trouble they still go out when they are at most
 * 12 hours, or 1 hour, late. Adding one that is there already does nothing.
 */
export const queueReminders = (pool: Pool, time: Date) =>
  write(
    pool,
    `INSERT INTO emails (appointment_id, kind, starts_at, created_at, next_try_at, expires_at)
     SELECT appointments.id, kind, starts_at, $1, $1, starts_at - before + late
     FROM (VALUES ('reminder_24h', interval '24 hours', interval '12 hours'),
                  ('reminder_2h', interval '2 hours', interval '1 hour')) AS reminders (kind, before, late)
     JOIN appointments ON starts_at <= $1::timestamptz + before AND starts_at > $1::timestamptz + before - late
     JOIN users ON users.id = customer_id
     WHERE status = 'booked' AND email_confirmed_at IS NOT NULL AND time_set_at < starts_at - before
     ON CONFLICT DO NOTHING`,
    [time.toISOString()],
  );

interface Claimed extends Omit<EmailFacts, 'kind'> {
  id: string;
  kind: EmailFacts['kind'] | CodePurpose;
  /** Set for an email with a code. It then has no facts about an appointment. */
  codeId: string | null;
  tries: number;
  email: string;
  wasSending: boolean;
  isExpired: boolean;
  isOutdated: boolean;
}

/** Any row that is due, with all that the email says as it is now. No two servers get the same one. */
const NEXT_EMAIL = `
  SELECT emails.id, kind, tries, code_id AS "codeId", users.name AS customer, users.email,
    businesses.name AS practice, address, timezone, staff.name AS staff, old_staff.name AS "oldStaff",
    ${moment.text('emails.starts_at')} AS when, ${moment.text('old_starts_at')} AS "oldWhen",
    emails.status = 'sending' AS "wasSending",
    emails.expires_at <= $1 AS "isExpired",
    code_id IS NULL AND (email_confirmed_at IS NULL OR (
      kind <> 'cancelled' AND (appointments.status <> 'booked' OR appointments.starts_at <> emails.starts_at)
    )) AS "isOutdated"
  FROM emails
  LEFT JOIN account_codes ON account_codes.id = code_id
  LEFT JOIN appointments ON appointments.id = appointment_id
  JOIN users ON users.id = coalesce(user_id, customer_id)
  LEFT JOIN staff ON staff.id = staff_id
  LEFT JOIN businesses ON businesses.id = staff.business_id
  LEFT JOIN staff old_staff ON old_staff.id = old_staff_id
  WHERE emails.status IN ('waiting', 'sending') AND next_try_at <= $1
  ORDER BY next_try_at, emails.id
  LIMIT 1 FOR UPDATE OF emails SKIP LOCKED`;

const isReminder = ({ kind }: Claimed) => kind === 'reminder_24h' || kind === 'reminder_2h';

function contentOf(claimed: Claimed, secret: string) {
  const { kind, codeId, customer: name, email: address } = claimed;
  return codeId === null
    ? { to: { name, address }, ...writeEmail(claimed as EmailFacts) }
    : { to: { name: '', address }, ...writeCodeEmail(kind as CodePurpose, codeFor(secret, codeId)) };
}

export interface EmailWork {
  pool: Pool;
  send: SendMail;
  /** For the codes. */
  secret: string;
  now: () => Date;
  log: Log;
}

/**
 * Sends one email that is due. Returns false when there is none, or when the mail server has
 * trouble, so that nobody keeps asking it.
 *
 * It is marked as "sending" before it is sent. If the server crashes in between, nobody knows
 * whether it went out. A reminder is then given up, because it must never come twice. An email
 * about a change or with a code is sent again, because missing it is worse than getting it twice.
 */
export async function sendNextEmail({ pool, send, secret, now, log }: EmailWork): Promise<boolean> {
  const time = now().toISOString();
  const claimed = await inTransaction(pool, async (db) => {
    const { rows } = await db.query<Claimed>(NEXT_EMAIL, [time]);
    const next = rows[0];
    if (!next) return null;
    if (next.isOutdated) {
      await db.query('DELETE FROM emails WHERE id = $1', [next.id]);
      return 'skipped';
    }
    if (next.isExpired || (next.wasSending && isReminder(next))) {
      await db.query("UPDATE emails SET status = 'failed' WHERE id = $1", [next.id]);
      log(logLine({ event: 'emailGivenUp', email: next.id, kind: next.kind, cause: next.isExpired ? 'too late' : 'unsure' }));
      return 'skipped';
    }
    await db.query(
      `UPDATE emails SET status = 'sending', tries = tries + 1, next_try_at = $2::timestamptz + $3 * ${MINUTE} WHERE id = $1`,
      [next.id, time, TRY_MINUTES],
    );
    return { ...next, tries: next.tries + 1 };
  });
  if (claimed === null) return false;
  if (claimed === 'skipped') return true;

  const { id, kind, tries } = claimed;
  const outcome = await send({ id, kind, ...contentOf(claimed, secret) });
  const isOver = outcome.result === 'refused' || (outcome.result === 'unsure' && isReminder(claimed));
  const status = outcome.result === 'sent' ? 'sent' : isOver ? 'failed' : 'waiting';
  await write(
    pool,
    // Only if nobody took it over because this try took too long.
    `UPDATE emails SET status = $3, next_try_at = $4::timestamptz + $5 * ${MINUTE}
     WHERE id = $1 AND tries = $2 AND status = 'sending'`,
    [id, tries, status, now().toISOString(), Math.min(2 ** (tries - 1), MAX_WAIT_MINUTES)],
  );
  if (outcome.result === 'sent') return true;
  log(logLine({ event: 'emailNotSent', email: id, kind, result: outcome.result, isOver, cause: outcome.cause }));
  return outcome.result === 'refused';
}

/** SQL for how telling the customer about the owner's last change went. Null when there was nothing to tell. */
export const NOTICE = `(
  SELECT CASE emails.status WHEN 'sending' THEN 'waiting' ELSE emails.status END FROM emails
  WHERE appointment_id = appointments.id AND kind IN ('moved', 'cancelled')
  ORDER BY created_at DESC LIMIT 1)`;
