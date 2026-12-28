import { z } from 'zod';
import type { Database } from './database.js';
import { ApiError } from './errors.js';
import { findOffer, pickStaff, type Offer } from './openSlots.js';
import { durationMin, priceCents } from './services.js';
import { currency, idText } from './validation.js';

// What booking, moving and listing have in common for customers and owners.

export type Status = 'booked' | 'completed' | 'no_show' | 'cancelled';

export interface BookedTime {
  id: string;
  status: Status;
  startsAt: string;
  durationMin: number;
  service: { id: string; name: string };
  staff: { id: string; name: string };
}

export const moveBody = z.object({
  staffId: idText.nullable(),
  startsAt: z.iso
    .datetime('startsAt must be a time in UTC like 2027-01-12T08:00:00Z')
    .transform((text) => new Date(text)),
});

/** What every new appointment needs, whoever books it. */
export const newAppointment = z.object({
  requestId: idText,
  serviceId: idText,
  ...moveBody.shape,
  priceCents,
  currency,
  durationMin,
});

type Agreed = Pick<Offer, 'priceCents' | 'currency' | 'durationMin'>;

/** Nobody books at a price, currency or length they did not see. */
export function requireSameOffer(offer: Agreed, seen: Agreed): void {
  if (
    offer.priceCents !== seen.priceCents ||
    offer.currency !== seen.currency ||
    offer.durationMin !== seen.durationMin
  ) {
    throw new ApiError('SERVICE_CHANGED');
  }
}

interface NewAppointment {
  /** Null for a guest. */
  customerId: string | null;
  guest?: { name: string; phone: string | null };
  requestId: string;
  serviceId: string;
  staffId: string;
  startsAt: Date;
  /** Now. */
  time: Date;
}

/** Saves it with the length and price of the offer, and returns its ID. */
export async function insertAppointment(db: Database, offer: Agreed, appointment: NewAppointment): Promise<string> {
  const { customerId, guest, requestId, staffId, serviceId, startsAt, time } = appointment;
  const { rows } = await db.query<{ id: string }>(
    `INSERT INTO appointments (customer_id, guest_name, guest_phone, request_id, staff_id, service_id,
       starts_at, ends_at, price_cents, currency, time_set_at)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $7::timestamptz + $8 * interval '1 minute', $9, $10, $11) RETURNING id`,
    [
      customerId, guest?.name ?? null, guest?.phone ?? null, requestId, staffId, serviceId,
      startsAt.toISOString(), offer.durationMin, offer.priceCents, offer.currency, time.toISOString(),
    ],
  );
  return rows[0]!.id;
}

/** Who can take this appointment over, with its saved length, as if it were not there. */
export async function findMoves(db: Database, practiceId: string, old: BookedTime, staffId?: string | null) {
  const offer = await findOffer(db, practiceId, old.service.id, staffId, 'SERVICE_NOT_FOUND');
  return { ...offer, durationMin: old.durationMin, movingId: old.id };
}

export interface Move {
  practiceId: string;
  to: z.infer<typeof moveBody>;
  time: Date;
  /** See SlotOffer. */
  graceMs?: number;
  /** Throws when it cannot be moved any more. */
  requireChangeable: () => void;
}

/** Moves it, or does nothing when it is already there. Only call inside lockBusiness. */
export async function moveAppointment(db: Database, old: BookedTime, move: Move): Promise<void> {
  const { practiceId, to, time, graceMs, requireChangeable } = move;
  const sameTime = Date.parse(old.startsAt) === to.startsAt.getTime();
  if (old.status === 'booked' && sameTime && (to.staffId ?? old.staff.id) === old.staff.id) return;
  requireChangeable();
  const moves = { ...(await findMoves(db, practiceId, old, to.staffId)), graceMs };
  const staffId = await pickStaff(db, moves, to.startsAt, time, old.staff.id);
  await db.query(
    `UPDATE appointments SET staff_id = $2, starts_at = $3, ends_at = $3::timestamptz + (ends_at - starts_at),
       time_set_at = $4
     WHERE id = $1`,
    [old.id, staffId, to.startsAt.toISOString(), time.toISOString()],
  );
}

export const setStatus = (db: Database, id: string, status: Status) =>
  db.query('UPDATE appointments SET status = $2 WHERE id = $1', [id, status]);

const utc = (moment: string) => `to_char((${moment}) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`;
const local = (moment: string, format: string) => `to_char((${moment}) AT TIME ZONE timezone, '${format}')`;

/** SQL for one moment as the API writes it: in UTC, and the rest on the practice's clock. */
export const moment = {
  utc,
  date: (sql: string) => local(sql, 'YYYY-MM-DD'),
  time: (sql: string) => local(sql, 'HH24:MI'),
  /** For people to read. */
  text: (sql: string) => local(sql, 'FMDy FMDD FMMonth YYYY, FMHH12:MI AM'),
};

/** The columns that customers and owners both see. Use them with APPOINTMENT_TABLES. */
export const APPOINTMENT_COLUMNS = `appointments.id, status,
  ${utc('starts_at')} AS "startsAt", ${utc('ends_at')} AS "endsAt",
  ${moment.date('starts_at')} AS date, ${moment.time('starts_at')} AS "startTime",
  (extract(epoch FROM ends_at - starts_at) / 60)::int AS "durationMin",
  appointments.price_cents AS "priceCents", appointments.currency,
  json_build_object('id', services.id, 'name', services.name) AS service,
  json_build_object('id', staff.id, 'name', staff.name) AS staff`;

export const APPOINTMENT_TABLES = `appointments
  JOIN staff ON staff.id = staff_id
  JOIN services ON services.id = service_id
  JOIN businesses ON businesses.id = staff.business_id`;
