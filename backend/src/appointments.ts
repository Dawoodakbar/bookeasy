import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import {
  APPOINTMENT_COLUMNS,
  APPOINTMENT_TABLES,
  findMoves,
  insertAppointment,
  moment,
  moveAppointment,
  moveBody,
  newAppointment,
  requireSameOffer,
  setStatus,
  type BookedTime,
} from './appointmentChanges.js';
import { currentUser } from './auth.js';
import { inTransaction, lockBusiness, lockCustomer, type Database } from './database.js';
import { ApiError } from './errors.js';
import { isUpcoming, requireRoomToBook } from './limits.js';
import { checkDates, findOffer, listOpenSlots, pickStaff, slotsQuery } from './openSlots.js';
import { idText, parseInput, pathId } from './validation.js';

interface Appointment extends BookedTime {
  endsAt: string;
  date: string;
  startTime: string;
  priceCents: number;
  currency: string;
  changeUntil: string;
  changeUntilDate: string;
  changeUntilTime: string;
  canChange: boolean;
  practice: { id: string; name: string; address: string; timezone: string };
}

const MAX_PAST = 50;

const { requestId, ...agreed } = newAppointment.shape;
const bookBody = z.object({ requestId, practiceId: idText, ...agreed });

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
      requireSameOffer(offer, input);
      await requireRoomToBook(db, customerId, time);
      const staffId = await pickStaff(db, offer, input.startsAt, time);
      const id = await insertAppointment(db, offer, { ...input, customerId, staffId, time });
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
    const moves = await findMoves(pool, appointment.practice.id, appointment, staffId);
    res.json(await listOpenSlots(pool, moves, time, days, from));
  });

  router.put('/:id', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const to = await parseInput(moveBody, req.body);
    const appointment = await changeAppointment(pool, currentUser(res).id, id, now, (db, old, time) =>
      moveAppointment(db, old, {
        practiceId: old.practice.id,
        to,
        time,
        requireChangeable: () => requireChangeable(old),
      }),
    );
    res.json({ appointment });
  });

  router.post('/:id/cancel', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const appointment = await changeAppointment(pool, currentUser(res).id, id, now, async (db, old) => {
      if (old.status === 'cancelled') return;
      requireChangeable(old);
      await setStatus(db, id, 'cancelled');
    });
    res.json({ appointment });
  });

  return router;
}

function requireChangeable({ status, canChange }: Appointment): void {
  if (status !== 'booked') throw new ApiError('APPOINTMENT_CLOSED');
  if (!canChange) throw new ApiError('TOO_LATE');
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

const CHANGE_UNTIL = "starts_at - interval '24 hours'";

/** The appointments of customer $1 as the API shows them at the moment $2. */
const APPOINTMENTS = `
  SELECT ${APPOINTMENT_COLUMNS},
    ${moment.utc(CHANGE_UNTIL)} AS "changeUntil",
    ${moment.date(CHANGE_UNTIL)} AS "changeUntilDate",
    ${moment.time(CHANGE_UNTIL)} AS "changeUntilTime",
    status = 'booked' AND $2::timestamptz <= ${CHANGE_UNTIL} AS "canChange",
    json_build_object('id', businesses.id, 'name', businesses.name, 'address', address, 'timezone', timezone) AS practice
  FROM ${APPOINTMENT_TABLES}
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
