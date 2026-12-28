import { z } from 'zod';
import type { Database } from './database.js';

// Dates are plain text like "2027-01-12", local to the business. They never become a
// JavaScript Date in the server's timezone.

export const DAY_MS = 24 * 60 * 60 * 1000;

export const dateText = z.iso.date('Dates must be real dates like 2027-01-12');

/** A date to look something up. Years far away only cause trouble in the database. */
export const calendarDate = dateText.refine(
  (date) => date >= '2000-01-01' && date <= '2100-12-31',
  'Dates must be from 2000 to 2100',
);

/** Milliseconds of this date's midnight, as if it were in UTC. Good for counting days. */
export const dateMs = (date: string): number => Date.parse(`${date}T00:00:00Z`);

export const addDays = (date: string, days: number): string =>
  new Date(dateMs(date) + days * DAY_MS).toISOString().slice(0, 10);

/** The date in this timezone, which can differ from the server's date. */
export async function dateIn(db: Database, timezone: string, at: Date): Promise<string> {
  const { rows } = await db.query<{ date: string }>(
    `SELECT to_char($1::timestamptz AT TIME ZONE $2, 'YYYY-MM-DD') AS date`,
    [at.toISOString(), timezone],
  );
  return rows[0]!.date;
}
