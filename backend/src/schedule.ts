import { Router, type Request, type Response } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentBusiness } from './currentBusiness.js';
import { changeBusiness, type Database } from './database.js';
import { invalidInput, notFound } from './errors.js';
import { requireStaff } from './staff.js';
import { parseBody, pathId } from './validation.js';

// Dates and times stay plain text ("2027-01-12", "09:00") all the way to the database.
// They are local to the business; a JavaScript Date would pull in the server's timezone.

interface Period {
  weekday: number;
  startTime: string;
  endTime: string;
}

const MAX_PERIODS_PER_DAY = 6;
const MAX_DAYS_OFF = 366;
const DAY_MS = 24 * 60 * 60 * 1000;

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

const date = z.iso.date('Dates must be real dates like 2027-01-12');

const daysOffBody = z
  .object({ startDate: date, endDate: date })
  .refine((off) => off.endDate >= off.startDate, 'End date must not be before start date')
  .refine(
    (off) => (Date.parse(off.endDate) - Date.parse(off.startDate)) / DAY_MS + 1 <= MAX_DAYS_OFF,
    `Days off can cover at most ${MAX_DAYS_OFF} days`,
  );

const DAYS_OFF_COLUMNS = `time_off.id, to_char(start_date, 'YYYY-MM-DD') AS "startDate",
  to_char(end_date, 'YYYY-MM-DD') AS "endDate"`;

/** Working hours and days off of one staff member. Mounted under /staff/:id. */
export function scheduleRoutes(pool: Pool, now: () => Date): Router {
  const router = Router({ mergeParams: true });
  const staffId = (req: Request) => pathId(req.params.id);

  /** Today's date where the business is, which can differ from the server's date. */
  async function today(res: Response): Promise<string> {
    const { rows } = await pool.query<{ today: string }>(
      `SELECT to_char($1::timestamptz AT TIME ZONE $2, 'YYYY-MM-DD') AS today`,
      [now().toISOString(), currentBusiness(res).timezone],
    );
    return rows[0]!.today;
  }

  router.get('/working-hours', async (req, res) => {
    const id = staffId(req);
    await requireStaff(pool, currentBusiness(res).id, id);
    res.json({ workingHours: await listWorkingHours(pool, id) });
  });

  router.put('/working-hours', async (req, res) => {
    const id = staffId(req);
    const { workingHours } = parseBody(workingHoursBody, req.body);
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
    const input = parseBody(daysOffBody, req.body);
    if (input.endDate < (await today(res))) throw invalidInput('These days off are already over');
    const { rows } = await pool.query(
      `INSERT INTO time_off (staff_id, start_date, end_date)
       SELECT id, $3::date, $4::date FROM staff
       WHERE id = $1 AND business_id = $2 AND archived_at IS NULL
       RETURNING ${DAYS_OFF_COLUMNS}`,
      [id, currentBusiness(res).id, input.startDate, input.endDate],
    );
    if (!rows[0]) throw notFound();
    res.status(201).json({ daysOff: rows[0] });
  });

  router.delete('/time-off/:timeOffId', async (req, res) => {
    const { rowCount } = await pool.query(
      `DELETE FROM time_off USING staff
       WHERE time_off.id = $1 AND time_off.staff_id = $2
         AND staff.id = time_off.staff_id AND staff.business_id = $3 AND staff.archived_at IS NULL`,
      [pathId(req.params.timeOffId), staffId(req), currentBusiness(res).id],
    );
    if (!rowCount) throw notFound();
    res.status(204).end();
  });

  return router;
}

async function listWorkingHours(db: Database, staffId: string): Promise<Period[]> {
  const { rows } = await db.query<Period>(
    `SELECT weekday, to_char(start_time, 'HH24:MI') AS "startTime", to_char(end_time, 'HH24:MI') AS "endTime"
     FROM working_hours WHERE staff_id = $1 ORDER BY weekday, start_time`,
    [staffId],
  );
  return rows;
}
