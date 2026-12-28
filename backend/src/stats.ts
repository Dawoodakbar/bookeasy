import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentBusiness } from './currentBusiness.js';
import type { Database } from './database.js';
import { addDays, calendarDate, DAY_MS, dateIn, dateMs } from './dates.js';
import type { Fields } from './errors.js';
import { localDays } from './openSlots.js';
import { parseInput } from './validation.js';

const MAX_DAYS = 366;
/** Whole weeks, so that every weekday is in it equally often. */
const DEFAULT_DAYS = 28;

const DAYS = `days must be a whole number from 1 to ${MAX_DAYS}`;
const statsQuery = z.object({
  days: z
    .string(DAYS)
    .regex(/^[1-9]\d{0,2}$/, DAYS)
    .transform(Number)
    .refine((days) => days <= MAX_DAYS, DAYS)
    .optional(),
  from: calendarDate.optional(),
  to: calendarDate.optional(),
});

interface Counts {
  completed: number;
  noShow: number;
  notMarked: number;
  upcoming: number;
  cancelled: number;
}

/** How the practice is doing. Mount it behind requireBusiness. */
export function statsRoutes(pool: Pool, now: () => Date): Router {
  const router = Router();

  router.get('/', async (req, res) => {
    const input = await parseInput(statsQuery, req.query, (valid) => checkPeriod(valid, req.query));
    const { id, timezone } = currentBusiness(res);
    const time = now();
    const today = await dateIn(pool, timezone, time);
    const to = input.to ?? today;
    const from = input.from ?? addDays(to, 1 - (input.days ?? DEFAULT_DAYS));
    res.json({ today, from, to, ...(await countBookings(pool, id, from, to, time)) });
  });

  return router;
}

/** `sent` also has the values that are wrong, which are not missing. */
function checkPeriod({ from, to }: { from?: string; to?: string }, sent: Record<string, unknown>): Fields {
  const has = (name: string) => sent[name] !== undefined;
  if (has('days') && (has('from') || has('to'))) return { days: 'Use days, or from and to, but not both' };
  if (has('from') && !has('to')) return { to: 'to is missing' };
  if (has('to') && !has('from')) return { from: 'from is missing' };
  if (!from || !to) return {};
  if (to < from) return { to: 'The last day is before the first day' };
  const days = (dateMs(to) - dateMs(from)) / DAY_MS + 1;
  return days > MAX_DAYS ? { to: `Use at most ${MAX_DAYS} days` } : {};
}

/** One query, so that all numbers are of the same moment and always add up. */
async function countBookings(db: Database, practiceId: string, from: string, to: string, time: Date) {
  const { rows } = await db.query<Counts & { weekday: number; hour: number; firstNotMarked: string | null }>(
    `SELECT extract(dow FROM starts_at AT TIME ZONE timezone)::int AS weekday,
       extract(hour FROM starts_at AT TIME ZONE timezone)::int AS hour,
       (count(*) FILTER (WHERE status = 'completed'))::int AS completed,
       (count(*) FILTER (WHERE status = 'no_show'))::int AS "noShow",
       (count(*) FILTER (WHERE status = 'booked' AND ends_at <= $4))::int AS "notMarked",
       to_char(min(starts_at AT TIME ZONE timezone) FILTER (WHERE status = 'booked' AND ends_at <= $4),
         'YYYY-MM-DD') AS "firstNotMarked",
       (count(*) FILTER (WHERE status = 'booked' AND ends_at > $4))::int AS upcoming,
       (count(*) FILTER (WHERE status = 'cancelled'))::int AS cancelled
     FROM appointments
     JOIN staff ON staff.id = staff_id
     JOIN businesses ON businesses.id = staff.business_id
     WHERE businesses.id = $1 AND ${localDays('$2', '$3', 'timezone')} @> starts_at
     GROUP BY 1, 2 ORDER BY 1, 2`,
    [practiceId, from, to, time.toISOString()],
  );
  const sum = (name: keyof Counts) => rows.reduce((total, row) => total + row[name], 0);
  const taken = (row: Counts) => row.completed + row.noShow + row.notMarked + row.upcoming;
  return {
    bookings: {
      total: rows.reduce((total, row) => total + taken(row), 0),
      completed: sum('completed'),
      noShow: sum('noShow'),
      notMarked: sum('notMarked'),
      upcoming: sum('upcoming'),
      cancelled: sum('cancelled'),
    },
    // Dates as text are in order too.
    firstNotMarked: rows.flatMap((row) => row.firstNotMarked ?? []).sort()[0] ?? null,
    hours: rows
      .map((row) => ({ weekday: row.weekday, hour: row.hour, count: taken(row) }))
      .filter(({ count }) => count > 0),
  };
}
