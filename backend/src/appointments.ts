import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentUser } from './auth.js';
import { currency } from './business.js';
import { inTransaction, lockBusiness, lockCustomer, type Database } from './database.js';
import { ApiError } from './errors.js';
import { isUpcoming, requireRoomToBook } from './limits.js';
import { checkDates, findOffer, listOpenSlots, pickStaff, slotsQuery } from './openSlots.js';
import { durationMin, priceCents } from './services.js';
import { idText, parseInput, pathId } from './validation.js';

interface Appointment {
  id: string;
  status: 'booked' | 'completed' | 'no_show' | 'cancelled';
  startsAt: string;
  endsAt: string;
  date: string;
  startTime: string;
  durationMin: number;
  priceCents: number;
  currency: string;
  changeUntil: string;
  changeUntilDate: string;
  changeUntilTime: string;
  canChange: boolean;
  practice: { id: string; name: string; address: string; timezone: string };
  service: { id: string; name: string };
  staff: { id: string; name: string };
}

const MAX_PAST = 50;

const moveBody = z.object({
  staffId: idText.nullable(),
  startsAt: z.iso
    .datetime('startsAt must be a time in UTC like 2027-01-12T08:00:00Z')
    .transform((text) => new Date(text)),
});

const bookBody = z.object({
  requestId: idText,
  practiceId: idText,
  serviceId: idText,
  ...moveBody.shape,
  priceCents,
  currency,
  durationMin,
});

/** A customer's own appointments. Mount it behind requireUser and requireCustomer. */
export function appointmentRoutes(pool: Pool, now: () => Date): Router {
  const router = Router();

  router.get('/', async (_req, res) => {
    const { upcoming, past } = await listAppointments(pool, currentUser(res).id, now());
    res.json({ upcoming, past: past.slice(0, MAX_PAST), hasMorePast: past.length > MAX_PAST });
  });

  router.get('/:id', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    res.json({ appointment: await findAppointment(pool, currentUser(res).id, id, now()) });
  });

  router.post('/', async (req, res) => {
    const input = await parseInput(bookBody, req.body);
    const customerId = currentUser(res).id;
    const { status, appointment } = await inTransaction(pool, async (db) => {
      await lockCustomer(db, customerId);
      const { rows } = await db.query<{ id: string }>(
        'SELECT id FROM appointments WHERE customer_id = $1 AND request_id = $2',
        [customerId, input.requestId],
      );
      if (rows[0]) return { status: 200, appointment: await findAppointment(db, customerId, rows[0].id, now()) };

      await lockBusiness(db, input.practiceId, 'PRACTICE_NOT_FOUND');
      const time = now(); // After the waiting is over.
      const offer = await findOffer(db, input.practiceId, input.serviceId, input.staffId);
      if (
        offer.priceCents !== input.priceCents ||
        offer.currency !== input.currency ||
        offer.durationMin !== input.durationMin
      ) {
        throw new ApiError('SERVICE_CHANGED');
      }
      await requireRoomToBook(db, customerId, time);
      const staffId = await pickStaff(db, offer, input.startsAt, time);
      const id = await insertAppointment(db, [
        customerId, input.requestId, staffId, input.serviceId,
        input.startsAt.toISOString(), offer.durationMin, offer.priceCents, offer.currency,
      ]);
      return { status: 201, appointment: await findAppointment(db, customerId, id, time) };
    });
    res.status(status).json({ appointment });
  });

  router.get('/:id/slots', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const { staffId, from, days } = await parseInput(slotsQuery, req.query, checkDates);
    const time = now();
    const appointment = await findAppointment(pool, currentUser(res).id, id, time);
    requireChangeable(appointment);
    res.json(await listOpenSlots(pool, await findMoves(pool, appointment, staffId), time, days, from));
  });

  router.put('/:id', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const { staffId, startsAt } = await parseInput(moveBody, req.body);
    const customerId = currentUser(res).id;
    const appointment = await changeAppointment(pool, customerId, id, now, async (db, old, time) => {
      const sameTime = Date.parse(old.startsAt) === startsAt.getTime();
      if (old.status === 'booked' && sameTime && (staffId ?? old.staff.id) === old.staff.id) return;
      requireChangeable(old);
      const newStaffId = await pickStaff(db, await findMoves(db, old, staffId), startsAt, time, old.staff.id);
      await db.query(
        `UPDATE appointments SET staff_id = $2, starts_at = $3, ends_at = $3::timestamptz + (ends_at - starts_at)
         WHERE id = $1`,
        [id, newStaffId, startsAt.toISOString()],
      );
    });
    res.json({ appointment });
  });

  router.post('/:id/cancel', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const appointment = await changeAppointment(pool, currentUser(res).id, id, now, async (db, old) => {
      if (old.status === 'cancelled') return;
      requireChangeable(old);
      await db.query("UPDATE appointments SET status = 'cancelled' WHERE id = $1", [id]);
    });
    res.json({ appointment });
  });

  return router;
}

function requireChangeable({ status, canChange }: Appointment): void {
  if (status !== 'booked') throw new ApiError('APPOINTMENT_CLOSED');
  if (!canChange) throw new ApiError('TOO_LATE');
}

/** Who can take this appointment over, with its saved length, as if it were not there. */
async function findMoves(db: Database, { id, practice, service, durationMin }: Appointment, staffId?: string | null) {
  const offer = await findOffer(db, practice.id, service.id, staffId, 'SERVICE_NOT_FOUND');
  return { ...offer, durationMin, movingId: id };
}

/** Runs work while nobody else can change this appointment or its practice. Returns the result. */
function changeAppointment(
  pool: Pool,
  customerId: string,
  id: string,
  now: () => Date,
  work: (db: Database, old: Appointment, time: Date) => Promise<void>,
): Promise<Appointment> {
  return inTransaction(pool, async (db) => {
    await lockCustomer(db, customerId);
    const { practice } = await findAppointment(db, customerId, id, now());
    await lockBusiness(db, practice.id);
    const time = now(); // After the waiting is over, so read the appointment again too.
    await work(db, await findAppointment(db, customerId, id, time), time);
    return findAppointment(db, customerId, id, time);
  });
}

async function insertAppointment(db: Database, values: unknown[]): Promise<string> {
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO appointments
       (customer_id, request_id, staff_id, service_id, starts_at, ends_at, price_cents, currency)
     VALUES ($1, $2, $3, $4, $5, $5::timestamptz + $6 * interval '1 minute', $7, $8) RETURNING id`,
    values,
  );
  return rows[0]!.id;
}

const utc = (moment: string) => `to_char((${moment}) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`;

/** The appointments of customer $1 as the API shows them at the moment $2. */
const APPOINTMENTS = `
  SELECT appointments.id, status, ${utc('starts_at')} AS "startsAt", ${utc('ends_at')} AS "endsAt",
    to_char(starts_at AT TIME ZONE timezone, 'YYYY-MM-DD') AS date,
    to_char(starts_at AT TIME ZONE timezone, 'HH24:MI') AS "startTime",
    (extract(epoch FROM ends_at - starts_at) / 60)::int AS "durationMin",
    appointments.price_cents AS "priceCents", appointments.currency,
    ${utc("starts_at - interval '24 hours'")} AS "changeUntil",
    to_char((starts_at - interval '24 hours') AT TIME ZONE timezone, 'YYYY-MM-DD') AS "changeUntilDate",
    to_char((starts_at - interval '24 hours') AT TIME ZONE timezone, 'HH24:MI') AS "changeUntilTime",
    status = 'booked' AND $2::timestamptz <= starts_at - interval '24 hours' AS "canChange",
    json_build_object('id', businesses.id, 'name', businesses.name, 'address', address, 'timezone', timezone) AS practice,
    json_build_object('id', services.id, 'name', services.name) AS service,
    json_build_object('id', staff.id, 'name', staff.name) AS staff
  FROM appointments
  JOIN staff ON staff.id = staff_id
  JOIN services ON services.id = service_id
  JOIN businesses ON businesses.id = staff.business_id
  WHERE customer_id = $1`;

async function findAppointment(db: Database, customerId: string, id: string, time: Date): Promise<Appointment> {
  const { rows } = await db.query<Appointment>(`${APPOINTMENTS} AND appointments.id = $3`, [
    customerId, time.toISOString(), id,
  ]);
  if (!rows[0]) throw new ApiError('APPOINTMENT_NOT_FOUND');
  return rows[0];
}

/** One statement, so an appointment is never in both lists or in neither. `past` can have one too many. */
async function listAppointments(db: Database, customerId: string, time: Date) {
  const { rows } = await db.query<{ upcoming: Appointment[]; past: Appointment[] }>(
    `SELECT
       (SELECT coalesce(json_agg(a), '[]') FROM (
          ${APPOINTMENTS} AND ${isUpcoming('$2')} ORDER BY starts_at, appointments.id
        ) a) AS upcoming,
       (SELECT coalesce(json_agg(a), '[]') FROM (
          ${APPOINTMENTS} AND NOT ${isUpcoming('$2')} ORDER BY starts_at DESC, appointments.id LIMIT $3
        ) a) AS past`,
    [customerId, time.toISOString(), MAX_PAST + 1],
  );
  return rows[0]!;
}
