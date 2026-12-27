import type { Database } from './database.js';
import { addDays, DAY_MS, dateMs } from './dates.js';
import { freeStarts, toRealTime, type ClockSetting, type Interval } from './slots.js';

export interface Slot {
  startsAt: string;
  startTime: string;
  staffIds: string[];
}

export interface SlotRequest {
  timezone: string;
  /** Consecutive dates, in order. */
  dates: string[];
  /** Everyone to check, in the order they should be listed. */
  staffIds: string[];
  durationMin: number;
  /** Only slots later than this. */
  after: Date;
  /** The appointment that is being moved: its own time counts as free. */
  movingId?: string;
}

const MINUTE_MS = 60 * 1000;

/** Loads everything in three queries, whatever the number of days and staff, then calculates. */
export async function findFreeSlots(db: Database, request: SlotRequest): Promise<Map<string, Slot[]>> {
  const { timezone, dates, staffIds, durationMin, after, movingId } = request;
  const firstDate = dates[0];
  const lastDate = dates.at(-1);
  if (!firstDate || !lastDate) return new Map();

  // One day more on both sides: where clocks skip the hour before midnight, a period can run on into
  // the next day, and its slots must not depend on which dates were asked for.
  const [dayBefore, dayAfter] = [addDays(firstDate, -1), addDays(lastDate, 1)];
  // Wide enough for these dates in every timezone.
  const range = { start: dateMs(dayBefore) - DAY_MS, end: dateMs(dayAfter) + 2 * DAY_MS };
  const clock = await loadClock(db, timezone, range);
  const shifts = await loadShifts(db, staffIds, dayBefore, dayAfter);
  const appointments = await loadAppointments(db, staffIds, range, movingId);

  const slots = new Map<number, Slot & { date: string }>();
  for (const staffId of staffIds) {
    // All dates in one go, so this person's appointments are read through only once.
    const working = [...(shifts.get(staffId) ?? [])].flatMap(([date, hours]) =>
      hours.flatMap((shift) => toRealTime(dateMs(date) + shift.start, dateMs(date) + shift.end, clock)),
    );
    const busy = appointments.get(staffId) ?? [];
    for (const start of freeStarts(working, busy, durationMin * MINUTE_MS, after.getTime())) {
      const slot = slots.get(start);
      if (slot) slot.staffIds.push(staffId);
      else slots.set(start, { ...describe(start, clock), staffIds: [staffId] });
    }
  }
  const days = new Map<string, Slot[]>(dates.map((date) => [date, []]));
  for (const [, { date, ...slot }] of [...slots].sort(([a], [b]) => a - b)) days.get(date)?.push(slot);
  return days;
}

function describe(start: number, clock: ClockSetting[]) {
  const { offsetMs } = clock.findLast((setting) => setting.from <= start)!;
  const local = new Date(start + offsetMs).toISOString(); // What the practice's clock shows.
  return {
    date: local.slice(0, 10),
    startsAt: new Date(start).toISOString().replace('.000Z', 'Z'),
    startTime: local.slice(11, 16),
  };
}

/**
 * How far the practice's clock is from UTC during the range, and each moment that changes.
 *
 * PostgreSQL supplies the timezone rules, but is not asked to convert each working time: on a day
 * when clocks go forward it places 02:30 after 03:15, so a shift could end before it starts.
 */
async function loadClock(db: Database, timezone: string, range: Interval): Promise<ClockSetting[]> {
  const offsetAt = (moment: string) => `((${moment}) AT TIME ZONE $1 - (${moment}) AT TIME ZONE 'UTC')`;
  const { rows } = await db.query<{ from: number; offsetMs: number }>(
    `WITH days AS (
       SELECT day FROM generate_series($2::timestamptz, $3::timestamptz, interval '24 hours') AS day
     ), changes AS (
       SELECT $2::timestamptz AS moment
       UNION ALL
       -- Only a day whose offset differs at its two ends is searched, minute by minute.
       SELECT minute FROM days, generate_series(
         day + interval '1 minute', day + interval '24 hours', interval '1 minute') AS minute
       WHERE ${offsetAt('day')} <> ${offsetAt("day + interval '24 hours'")}
         AND ${offsetAt('minute')} <> ${offsetAt("minute - interval '1 minute'")}
     )
     SELECT (extract(epoch FROM moment) * 1000)::float8 AS "from",
       (extract(epoch FROM ${offsetAt('moment')}) * 1000)::float8 AS "offsetMs"
     FROM changes ORDER BY moment`,
    [timezone, new Date(range.start).toISOString(), new Date(range.end).toISOString()],
  );
  return rows;
}

/** Working hours per person and date, as time since midnight on the clock, without days off. */
async function loadShifts(db: Database, staffIds: string[], firstDate: string, lastDate: string) {
  const { rows } = await db.query<{ staffId: string; date: string; startMin: number; endMin: number }>(
    `SELECT working_hours.staff_id AS "staffId", to_char(date, 'YYYY-MM-DD') AS date,
       (extract(epoch FROM start_time) / 60)::int AS "startMin",
       (extract(epoch FROM end_time) / 60)::int AS "endMin"
     FROM (SELECT $2::date + n AS date FROM generate_series(0, $3::date - $2::date) AS n) AS dates
     JOIN working_hours ON weekday = extract(dow FROM date)
     WHERE working_hours.staff_id = ANY($1::uuid[]) AND NOT EXISTS (
       SELECT 1 FROM time_off
       WHERE time_off.staff_id = working_hours.staff_id AND date BETWEEN start_date AND end_date
     )`,
    [staffIds, firstDate, lastDate],
  );
  const shifts = new Map<string, Map<string, Interval[]>>();
  for (const { staffId, date, startMin, endMin } of rows) {
    const days = shifts.get(staffId) ?? new Map<string, Interval[]>();
    shifts.set(staffId, days);
    const hours = days.get(date) ?? [];
    days.set(date, hours);
    hours.push({ start: startMin * MINUTE_MS, end: endMin * MINUTE_MS });
  }
  return shifts;
}

/** Everything that blocks time in the range, including what began before it or ends after it. */
async function loadAppointments(db: Database, staffIds: string[], range: Interval, exceptId?: string) {
  // The same expressions as the no_overlap constraint, so its index is used.
  const { rows } = await db.query<Interval & { staffId: string }>(
    `SELECT staff_id AS "staffId",
       (extract(epoch FROM starts_at) * 1000)::float8 AS start,
       (extract(epoch FROM ends_at) * 1000)::float8 AS "end"
     FROM unnest($1::uuid[]) AS wanted (id) JOIN appointments ON staff_id = wanted.id
     WHERE status <> 'cancelled' AND tstzrange(starts_at, ends_at) && tstzrange($2, $3)
       AND ($4::uuid IS NULL OR appointments.id <> $4)`,
    [staffIds, new Date(range.start).toISOString(), new Date(range.end).toISOString(), exceptId ?? null],
  );
  return Map.groupBy(rows, (row) => row.staffId);
}
