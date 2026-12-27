import { Router, type Request, type Response } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentBusiness } from './currentBusiness.js';
import { changeBusiness, type Database } from './database.js';
import { DAY_MS, dateIn, dateMs, dateText } from './dates.js';
import { ApiError, type Fields } from './errors.js';
import { isUpcoming } from './limits.js';
import { localDays } from './openSlots.js';
import { requireStaff } from './staff.js';
import { parseInput, pathId } from './validation.js';

// Dates and times stay plain text ("2027-01-12", "09:00") all the way to the database.

interface Period {
  weekday: number;
  startTime: string;
  endTime: string;
}

const MAX_PERIODS_PER_DAY = 6;
const MAX_DAYS_OFF = 366;

const time = z.string('Times must look like 09:00').regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Times must look like 09:00');
const WEEKDAY = 'Weekday must be 0 (Sunday) to 6 (Saturday)';

const workingHoursBody = z.object({
  workingHours: z
    .array(
      z
        .object({ weekday: z.int(WEEKDAY).min(0, WEEKDAY).max(6, WEEKDAY), startTime: time, endTime: time })
        .refine((period) => period.endTime > period.startTime, 'End time must be after start time'),
      'workingHours must be a list',
    )
    .superRefine((periods, ctx) => {
      const problem = findDayProblem(periods);
      if (problem) ctx.addIssue({ code: 'custom', message: problem });
    }),
});

function findDayProblem(periods: Period[]): string | undefined {
  for (let weekday = 0; weekday <= 6; weekday++) {
    const day = periods
      .filter((period) => period.weekday === weekday)
      .sort((a, b) => a.startTime.localeCompare(b.startTime));
    if (day.length > MAX_PERIODS_PER_DAY) return `Use at most ${MAX_PERIODS_PER_DAY} periods per day`;
    if (day.some((period, i) => i > 0 && period.startTime < day[i - 1]!.endTime)) {
      return 'Working hours on the same day overlap';
    }
  }
  return undefined;
}

const daysOffBody = z.object({ startDate: dateText, endDate: dateText });

function findDaysOffProblem(today: string, startDate?: string, endDate?: string): string | undefined {
  if (!endDate) return undefined;
  if (startDate && endDate < startDate) return 'End date must not be before start date';
  if (startDate && (dateMs(endDate) - dateMs(startDate)) / DAY_MS + 1 > MAX_DAYS_OFF) {
    return `Days off can cover at most ${MAX_DAYS_OFF} days`;
  }
  return endDate < today ? 'These days off are already over' : undefined;
}

const DAYS_OFF_COLUMNS = `time_off.id, to_char(start_date, 'YYYY-MM-DD') AS "startDate",
  to_char(end_date, 'YYYY-MM-DD') AS "endDate"`;

/** Working hours and days off of one staff member. Mounted under /staff/:id. */
export function scheduleRoutes(pool: Pool, now: () => Date): Router {
  const router = Router({ mergeParams: true });
  const staffId = (req: Request) => pathId(req.params.id, 'STAFF_NOT_FOUND');

  const today = (res: Response) => dateIn(pool, currentBusiness(res).timezone, now());

  router.get('/working-hours', async (req, res) => {
    const id = staffId(req);
    await requireStaff(pool, currentBusiness(res).id, id);
    res.json({ workingHours: await listWorkingHours(pool, id) });
  });

  router.put('/working-hours', async (req, res) => {
    const id = staffId(req);
    const { workingHours } = await parseInput(workingHoursBody, req.body);
    const businessId = currentBusiness(res).id;
    const saved = await changeBusiness(pool, businessId, async (db) => {
      await requireStaff(db, businessId, id);
      await db.query('DELETE FROM working_hours WHERE staff_id = $1', [id]);
      await db.query(
        `INSERT INTO working_hours (staff_id, weekday, start_time, end_time)
         SELECT $1, * FROM unnest($2::smallint[], $3::time[], $4::time[])`,
        [
          id,
          workingHours.map((period) => period.weekday),
          workingHours.map((period) => period.startTime),
          workingHours.map((period) => period.endTime),
        ],
      );
      return listWorkingHours(db, id);
    });
    res.json({ workingHours: saved });
  });

  router.get('/time-off', async (req, res) => {
    const id = staffId(req);
    await requireStaff(pool, currentBusiness(res).id, id);
    const { rows } = await pool.query(
      `SELECT ${DAYS_OFF_COLUMNS} FROM time_off WHERE staff_id = $1 AND end_date >= $2::date
       ORDER BY start_date, end_date, id`,
      [id, await today(res)],
    );
    res.json({ timeOff: rows });
  });

  router.post('/time-off', async (req, res) => {
    const id = staffId(req);
    const input = await parseInput(daysOffBody, req.body, async ({ startDate, endDate }): Promise<Fields> => {
      const problem = findDaysOffProblem(await today(res), startDate, endDate);
      return problem ? { endDate: problem } : {};
    });
    const businessId = currentBusiness(res).id;
    const saved = await changeBusiness(pool, businessId, async (db) => {
      await requireStaff(db, businessId, id);
      const { rows } = await db.query(
        `INSERT INTO time_off (staff_id, start_date, end_date) VALUES ($1, $2, $3) RETURNING ${DAYS_OFF_COLUMNS}`,
        [id, input.startDate, input.endDate],
      );
      return { daysOff: rows[0], appointmentCount: await countAppointments(db, id, input, now()) };
    });
    res.status(201).json(saved);
  });

  router.delete('/time-off/:timeOffId', async (req, res) => {
    const id = staffId(req);
    const timeOffId = pathId(req.params.timeOffId, 'TIME_OFF_NOT_FOUND');
    const businessId = currentBusiness(res).id;
    await changeBusiness(pool, businessId, async (db) => {
      await requireStaff(db, businessId, id);
      const { rowCount } = await db.query('DELETE FROM time_off WHERE id = $1 AND staff_id = $2', [timeOffId, id]);
      if (!rowCount) throw new ApiError('TIME_OFF_NOT_FOUND');
    });
    res.status(204).end();
  });

  return router;
}

/** How many upcoming appointments of this person touch these days. */
async function countAppointments(db: Database, staffId: string, days: z.infer<typeof daysOffBody>, time: Date) {
  const { rows } = await db.query<{ count: number }>(
    `SELECT count(*)::int AS count
     FROM appointments JOIN staff ON staff.id = staff_id JOIN businesses ON businesses.id = business_id
     WHERE staff_id = $1 AND ${isUpcoming('$2')}
       AND tstzrange(starts_at, ends_at) && ${localDays('$3', '$4', 'timezone')}`,
    [staffId, time.toISOString(), days.startDate, days.endDate],
  );
  return rows[0]!.count;
}

async function listWorkingHours(db: Database, staffId: string): Promise<Period[]> {
  const { rows } = await db.query<Period>(
    `SELECT weekday, to_char(start_time, 'HH24:MI') AS "startTime", to_char(end_time, 'HH24:MI') AS "endTime"
     FROM working_hours WHERE staff_id = $1 ORDER BY weekday, start_time`,
    [staffId],
  );
  return rows;
}
