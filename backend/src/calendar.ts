import { Router, type Response } from 'express';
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
import { currentBusiness } from './currentBusiness.js';
import { changeBusiness, type Database } from './database.js';
import { addDays, calendarDate, dateIn, dateMs } from './dates.js';
import { NOTICE, queueCancelled, queueMoved } from './emails.js';
import { ApiError } from './errors.js';
import { checkDates, findOffer, listOpenSlots, localDays, pickStaff, slotsQuery } from './openSlots.js';
import { SLOT_STEP_MS } from './slots.js';
import { idText, nameText, parseInput, pathId } from './validation.js';

interface OwnerAppointment extends BookedTime {
  endsAt: string;
  date: string;
  startTime: string;
  endTime: string;
  priceCents: number;
  currency: string;
  timezone: string;
  hasStarted: boolean;
  hasEnded: boolean;
  person: { name: string; email: string | null; phone: string | null; isGuest: boolean; getsEmails: boolean };
  /** The email about the owner's last change. */
  notice: 'waiting' | 'sent' | 'failed' | null;
}

/** Somebody at the desk can still get the quarter of an hour that has just begun. */
const graceMs = SLOT_STEP_MS;

const weekQuery = z.object({ date: calendarDate.optional() });

const newSlotsQuery = z.object({ ...slotsQuery.shape, serviceId: idText });

const PHONE = 'Enter a phone number like 0300 1234567, or leave it empty';
const guestBody = z.object({
  ...newAppointment.shape,
  guestName: nameText,
  guestPhone: z
    .string(PHONE)
    .trim()
    .max(30, PHONE)
    .regex(/^[\d+\-(). /]*$/, PHONE)
    .refine((text) => text.replace(/\D/g, '').length >= 5, PHONE)
    .nullable(),
});

const statusBody = z.object({
  status: z.enum(['booked', 'completed', 'no_show'], 'status must be booked, completed or no_show'),
});

/** All appointments of the owner's practice. Mount it behind requireBusiness. */
export function calendarRoutes(pool: Pool, now: () => Date): Router {
  const router = Router();
  const businessId = (res: Response) => currentBusiness(res).id;

  router.get('/appointments', async (req, res) => {
    const { date } = await parseInput(weekQuery, req.query);
    const { id, timezone } = currentBusiness(res);
    const time = now();
    const today = await dateIn(pool, timezone, time);
    const monday = mondayOf(date ?? today);
    const appointments = await listWeek(pool, id, monday, time);
    const days = Array.from({ length: 7 }, (_, i) => addDays(monday, i));
    res.json({
      today,
      days: days.map((day) => ({ date: day, appointments: appointments.filter((one) => one.date === day) })),
    });
  });

  router.get('/slots', async (req, res) => {
    const { serviceId, staffId, from, days } = await parseInput(newSlotsQuery, req.query, checkDates);
    const offer = await findOffer(pool, businessId(res), serviceId, staffId, 'SERVICE_NOT_FOUND');
    res.json(await listOpenSlots(pool, { ...offer, graceMs }, now(), days, from));
  });

  router.post('/appointments', async (req, res) => {
    const input = await parseInput(guestBody, req.body);
    const practiceId = businessId(res);
    const { status, appointment } = await changeBusiness(pool, practiceId, async (db) => {
      const time = now(); // After the waiting is over.
      const sentBefore = await findRequest(db, practiceId, input.requestId);
      if (sentBefore) return { status: 200, appointment: await findOne(db, practiceId, sentBefore, time) };

      const offer = await findOffer(db, practiceId, input.serviceId, input.staffId, 'SERVICE_NOT_FOUND');
      requireSameOffer(offer, input);
      const staffId = await pickStaff(db, { ...offer, graceMs }, input.startsAt, time);
      const guest = { name: input.guestName, phone: input.guestPhone };
      const id = await insertAppointment(db, offer, { ...input, customerId: null, guest, staffId, time });
      return { status: 201, appointment: await findOne(db, practiceId, id, time) };
    });
    res.status(status).json({ appointment });
  });

  router.get('/appointments/:id', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    res.json({ appointment: await findOne(pool, businessId(res), id, now()) });
  });

  router.get('/appointments/:id/slots', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const { staffId, from, days } = await parseInput(slotsQuery, req.query, checkDates);
    const time = now();
    const appointment = await findOne(pool, businessId(res), id, time);
    requireBooked(appointment);
    const moves = await findMoves(pool, businessId(res), appointment, staffId);
    res.json(await listOpenSlots(pool, { ...moves, graceMs }, time, days, from));
  });

  /** Runs work while nobody else can change this appointment, and returns the result. */
  const change = (res: Response, id: string, work: (db: Database, old: OwnerAppointment, time: Date) => Promise<unknown>) =>
    changeBusiness(pool, businessId(res), async (db) => {
      const time = now();
      await work(db, await findOne(db, businessId(res), id, time), time);
      return findOne(db, businessId(res), id, time);
    });

  router.put('/appointments/:id', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const to = await parseInput(moveBody, req.body);
    const appointment = await change(res, id, async (db, old, time) => {
      await moveAppointment(db, old, {
        practiceId: businessId(res),
        to,
        time,
        graceMs,
        requireChangeable: () => requireBooked(old),
      });
      const moved = await findOne(db, businessId(res), id, time);
      const isSame = moved.startsAt === old.startsAt && moved.staff.id === old.staff.id;
      if (!isSame && !old.person.isGuest) await queueMoved(db, old, moved, time);
    });
    res.json({ appointment });
  });

  router.post('/appointments/:id/cancel', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const appointment = await change(res, id, async (db, old, time) => {
      if (old.status === 'cancelled') return;
      requireBooked(old);
      await setStatus(db, id, 'cancelled');
      if (!old.person.isGuest) await queueCancelled(db, old, time);
    });
    res.json({ appointment });
  });

  router.put('/appointments/:id/status', async (req, res) => {
    const id = pathId(req.params.id, 'APPOINTMENT_NOT_FOUND');
    const { status } = await parseInput(statusBody, req.body);
    const appointment = await change(res, id, async (db, old) => {
      if (old.status === status) return;
      if (old.status === 'cancelled') throw new ApiError('APPOINTMENT_CLOSED');
      if (!old.hasStarted) throw new ApiError('TOO_EARLY');
      await setStatus(db, id, status);
    });
    res.json({ appointment });
  });

  return router;
}

function requireBooked({ status }: OwnerAppointment): void {
  if (status !== 'booked') throw new ApiError('APPOINTMENT_CLOSED');
}

/** The Monday of the week this date is in. */
function mondayOf(date: string): string {
  const weekday = new Date(dateMs(date)).getUTCDay(); // 0 is Sunday.
  return addDays(date, -((weekday + 6) % 7));
}

/** An earlier booking with this ID, sent by the owner of this practice. */
async function findRequest(db: Database, practiceId: string, requestId: string): Promise<string | undefined> {
  const { rows } = await db.query<{ id: string }>(
    `SELECT appointments.id FROM appointments JOIN staff ON staff.id = staff_id
     WHERE request_id = $1 AND customer_id IS NULL AND business_id = $2`,
    [requestId, practiceId],
  );
  return rows[0]?.id;
}

/** The appointments of practice $1 as its owner sees them at the moment $2. */
const APPOINTMENTS = `
  SELECT ${APPOINTMENT_COLUMNS}, ${moment.time('ends_at')} AS "endTime", timezone,
    starts_at <= $2::timestamptz AS "hasStarted", ends_at <= $2::timestamptz AS "hasEnded",
    json_build_object(
      'name', coalesce(users.name, guest_name), 'email', users.email, 'phone', guest_phone,
      'isGuest', users.id IS NULL, 'getsEmails', email_confirmed_at IS NOT NULL
    ) AS person, ${NOTICE} AS notice
  FROM ${APPOINTMENT_TABLES}
  LEFT JOIN users ON users.id = customer_id
  WHERE businesses.id = $1`;

async function findOne(db: Database, practiceId: string, id: string, time: Date): Promise<OwnerAppointment> {
  const { rows } = await db.query<OwnerAppointment>(`${APPOINTMENTS} AND appointments.id = $3`, [
    practiceId, time.toISOString(), id,
  ]);
  if (!rows[0]) throw new ApiError('APPOINTMENT_NOT_FOUND');
  return rows[0];
}

/** Everything that starts in the seven days from this Monday. */
async function listWeek(db: Database, practiceId: string, monday: string, time: Date): Promise<OwnerAppointment[]> {
  const { rows } = await db.query<OwnerAppointment>(
    `${APPOINTMENTS} AND ${localDays('$3', '$4', 'timezone')} @> starts_at
     ORDER BY starts_at, lower(staff.name), staff.id, appointments.id`,
    [practiceId, time.toISOString(), monday, addDays(monday, 6)],
  );
  return rows;
}
