import { z } from 'zod';
import { OFFERS } from './bookable.js';
import type { Database } from './database.js';
import { addDays, DAY_MS, dateIn, dateText } from './dates.js';
import { ApiError, type ErrorCode, type Fields } from './errors.js';
import { findFreeSlots, type Slot } from './freeSlots.js';
import { idText } from './validation.js';

const BOOKING_WINDOW_DAYS = 90;
const LAST_DATE = '9999-12-31'; // The last one that can be written as YYYY-MM-DD.
const DAYS = 'days must be a whole number from 1 to 31';

export const slotsQuery = z.object({
  staffId: idText.optional(),
  from: dateText.optional(),
  days: z
    .string(DAYS)
    .regex(/^([1-9]|[12]\d|3[01])$/, DAYS)
    .default('7')
    .transform(Number),
});

/** For parseInput, together with slotsQuery. */
export const checkDates = ({ from, days }: { from?: string; days?: number }): Fields =>
  from && days && from > addDays(LAST_DATE, 1 - days) ? { from: 'These dates are too far away' } : {};

export interface Offer {
  timezone: string;
  currency: string;
  durationMin: number;
  priceCents: number;
  /** Who offers the service, by name. */
  staffIds: string[];
}

/** What can be booked for this service; with one person when staffId is given. */
export async function findOffer(
  db: Database,
  practiceId: string,
  serviceId: string,
  staffId?: string | null,
  nothingAtAll: ErrorCode = 'PRACTICE_NOT_FOUND',
): Promise<Offer> {
  const { rows } = await db.query<Omit<Offer, 'staffIds'> & { staffId: string }>(
    `SELECT businesses.timezone, businesses.currency, services.duration_min AS "durationMin",
       services.price_cents AS "priceCents", staff.id AS "staffId"
     FROM ${OFFERS} offers
     JOIN businesses ON businesses.id = offers.business_id
     JOIN services ON services.id = offers.service_id
     JOIN staff ON staff.id = offers.staff_id
     WHERE offers.business_id = $1 AND offers.service_id = $2 AND ($3::uuid IS NULL OR offers.staff_id = $3)
     ORDER BY lower(staff.name), staff.name, staff.id`,
    [practiceId, serviceId, staffId ?? null],
  );
  if (!rows[0]) throw new ApiError((await findWhatIsMissing(db, practiceId, serviceId)) ?? nothingAtAll);
  const { staffId: _, ...offer } = rows[0];
  return { ...offer, staffIds: rows.map((row) => row.staffId) };
}

async function findWhatIsMissing(db: Database, practiceId: string, serviceId: string): Promise<ErrorCode | undefined> {
  const { rows } = await db.query<{ hasService: boolean }>(
    `SELECT bool_or(service_id = $2) AS "hasService" FROM ${OFFERS} offers WHERE business_id = $1 GROUP BY business_id`,
    [practiceId, serviceId],
  );
  if (!rows[0]) return undefined;
  return rows[0].hasService ? 'STAFF_NOT_FOUND' : 'SERVICE_NOT_FOUND';
}

type SlotOffer = Pick<Offer, 'timezone' | 'durationMin' | 'staffIds'> & {
  /** An appointment that is being moved, so its own time counts as free. */
  movingId?: string;
  /** Also gives times that began less than this long ago, for somebody at the desk. */
  graceMs?: number;
};

/** The answer of both slots paths. Booking and moving use it too, so they always agree. */
export async function listOpenSlots(db: Database, offer: SlotOffer, time: Date, days: number, from?: string) {
  const today = await dateIn(db, offer.timezone, time);
  const lastDate = addDays(today, BOOKING_WINDOW_DAYS);
  const first = from ?? today;
  const dates = Array.from({ length: days }, (_, i) => addDays(first, i));

  const open = dates.filter((date) => date >= today && date <= lastDate);
  const after = new Date(time.getTime() - (offer.graceMs ?? 0));
  const slots = await findFreeSlots(db, { ...offer, dates: open, after });
  return { today, lastDate, days: dates.map((date) => ({ date, slots: slots.get(date) ?? ([] as Slot[]) })) };
}

/**
 * Who gets an appointment that starts then: `keep` when free, or else whoever is free and has the
 * fewest appointments that day. Throws SLOT_TAKEN when nobody is. Only call inside lockBusiness.
 */
export async function pickStaff(db: Database, offer: SlotOffer, startsAt: Date, time: Date, keep?: string): Promise<string> {
  // Years that PostgreSQL cannot read never get that far. The exact limits are checked below.
  const daysAhead = (startsAt.getTime() - time.getTime()) / DAY_MS;
  if (daysAhead < -1 || daysAhead > BOOKING_WINDOW_DAYS + 2) throw new ApiError('SLOT_TAKEN');

  const date = await dateIn(db, offer.timezone, startsAt);
  const { days } = await listOpenSlots(db, offer, time, 1, date);
  const free = days[0]!.slots.find((slot) => Date.parse(slot.startsAt) === startsAt.getTime())?.staffIds;
  if (!free) throw new ApiError('SLOT_TAKEN');
  if (keep && free.includes(keep)) return keep;
  if (free.length === 1) return free[0]!;

  // `free` is in order of name, so the first one wins a tie.
  const { rows } = await db.query<{ id: string }>(
    `SELECT free.id FROM unnest($1::uuid[]) WITH ORDINALITY AS free (id, place)
     LEFT JOIN appointments ON staff_id = free.id AND status <> 'cancelled'
       AND tstzrange(starts_at, ends_at) && ${localDays('$2', '$2', '$3')}
     GROUP BY free.id, place ORDER BY count(appointments.id), place LIMIT 1`,
    [free, date, offer.timezone],
  );
  return rows[0]!.id;
}

/** SQL for the time from the start of one local date to the end of another. */
export const localDays = (first: string, last: string, timezone: string): string =>
  `tstzrange(${first}::date::timestamp AT TIME ZONE ${timezone}, (${last}::date + 1)::timestamp AT TIME ZONE ${timezone})`;
