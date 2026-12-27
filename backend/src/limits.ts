import type { Database } from './database.js';
import { ApiError } from './errors.js';

/** The most active rows one business can have. Keeps pages and slot answers a sensible size. */
const MAX_ACTIVE = { staff: 50, services: 100 };

/**
 * Throws 409 when the business has no room for one more. Only call inside changeBusiness, in the
 * same transaction as the insert; otherwise requests at the same moment could pass the limit.
 */
export async function requireRoom(db: Database, table: keyof typeof MAX_ACTIVE, businessId: string): Promise<void> {
  const { rows } = await db.query<{ count: number }>(
    `SELECT count(*)::int AS count FROM ${table} WHERE business_id = $1 AND archived_at IS NULL`,
    [businessId],
  );
  if (rows[0]!.count >= MAX_ACTIVE[table]) {
    throw new ApiError('LIMIT_REACHED', { message: `A business can have at most ${MAX_ACTIVE[table]} ${table}` });
  }
}

const MAX_UPCOMING = 10;

/** SQL for "booked and not ended yet" at this moment. */
export const isUpcoming = (moment: string): string =>
  `(appointments.status = 'booked' AND appointments.ends_at > ${moment}::timestamptz)`;

async function countUpcoming(db: Database, column: 'customer_id' | 'staff_id' | 'service_id', id: string, time: Date) {
  const { rows } = await db.query<{ count: number }>(
    `SELECT count(*)::int AS count FROM appointments WHERE ${column} = $1 AND ${isUpcoming('$2')}`,
    [id, time.toISOString()],
  );
  return rows[0]!.count;
}

/** Throws 409 when this customer has enough appointments. Only call after lockCustomer. */
export async function requireRoomToBook(db: Database, customerId: string, time: Date): Promise<void> {
  if ((await countUpcoming(db, 'customer_id', customerId, time)) >= MAX_UPCOMING) {
    throw new ApiError('LIMIT_REACHED', { message: `You can have at most ${MAX_UPCOMING} upcoming appointments` });
  }
}

/** Throws 409 when this cannot be removed yet. Only call inside changeBusiness. */
export async function requireNoAppointments(
  db: Database,
  column: 'staff_id' | 'service_id',
  id: string,
  time: Date,
): Promise<void> {
  if (await countUpcoming(db, column, id, time)) throw new ApiError('HAS_APPOINTMENTS');
}
