import { AsyncLocalStorage } from 'node:async_hooks';
import pg, { type Pool, type PoolClient, type QueryResultRow } from 'pg';
import { ApiError, type ErrorCode } from './errors.js';
import { DATABASE_LIMITS } from './timeouts.js';

export const TOO_SLOW = 'The request took too long';

/** Anything that can run a query: the pool, or one connection inside a transaction. */
export type Database = Pick<PoolClient, 'query'>;

/**
 * The connections of the app. They can only read, except inside inTransaction and write below.
 * So a change that forgets to use those fails at once, instead of skipping their checks.
 */
export const createPool = (url: string, options: pg.PoolConfig = {}): Pool =>
  new pg.Pool({
    connectionString: url,
    options: '-c default_transaction_read_only=on',
    ...DATABASE_LIMITS,
    ...options,
  });

/** The request that the running code works for. `ended` means it already had its answer. */
export const currentRequest = new AsyncLocalStorage<{ ended: boolean }>();

/** Someone who was told "try again" must not find that the first try was saved later after all. */
function stopIfRequestEnded(): void {
  if (currentRequest.getStore()?.ended) throw new ApiError('DATABASE_UNAVAILABLE', { cause: new Error(TOO_SLOW) });
}

const UNAVAILABLE_STATES = new Set([
  '57P01', // Being shut down
  '57P02', // Crashed
  '57P03', // Starting up
  '57014', // Took longer than statement_timeout
  '55P03', // Waited too long for a lock
  '25P03', // Idle in a transaction for too long
  '40P01', // Two changes waited for each other; PostgreSQL undid this one
  '40001', // Clashed with another change; undone too
]);
const NETWORK_CODES = new Set([
  'ECONNREFUSED', 'ECONNRESET', 'ECONNABORTED', 'EPIPE', 'ETIMEDOUT',
  'ENOTFOUND', 'EAI_AGAIN', 'EHOSTUNREACH', 'ENETUNREACH',
]);
/** The pg library gives these no code. */
export const CONNECTION_MESSAGES = new Set([
  'timeout exceeded when trying to connect',
  'timeout expired',
  'Connection terminated',
  'Connection terminated unexpectedly',
  'Connection terminated due to connection timeout',
  'Client has encountered a connection error and is not queryable',
  'Client was closed and is not queryable',
  'Query read timeout',
]);

/** True when the database is off, full or too slow, so trying again later can help. */
export function isDatabaseUnavailable(err: unknown): boolean {
  if (!(err instanceof Error)) return false;
  const { code } = err as { code?: unknown };
  if (err instanceof pg.DatabaseError) {
    // Class 08 is connection trouble; class 53 is too many connections, or no memory or disk left.
    return typeof code === 'string' && (/^(08|53)/.test(code) || UNAVAILABLE_STATES.has(code));
  }
  return (typeof code === 'string' && NETWORK_CODES.has(code)) || CONNECTION_MESSAGES.has(err.message);
}

/**
 * Database rules that a request can break although every check passed, because something else
 * changed at the same moment. Breaking any other rule is a bug, and gives a 500.
 */
export const RULE_ERRORS: Record<string, ErrorCode> = {
  users_email_unique: 'EMAIL_TAKEN',
  businesses_owner_id_key: 'BUSINESS_EXISTS',
  businesses_owner_id_fkey: 'LOGIN_REQUIRED', // The account was just deleted.
  staff_business_id_fkey: 'BUSINESS_NOT_SET_UP',
  services_business_id_fkey: 'BUSINESS_NOT_SET_UP',
  staff_services_staff_id_fkey: 'STAFF_NOT_FOUND',
  staff_services_service_id_fkey: 'SERVICE_NOT_FOUND',
  working_hours_staff_id_fkey: 'STAFF_NOT_FOUND',
  time_off_staff_id_fkey: 'STAFF_NOT_FOUND',
  no_overlap: 'SLOT_TAKEN',
};

/** The name of the database rule that was broken, if that is what happened. */
export const brokenRule = (err: unknown): string | undefined =>
  err instanceof pg.DatabaseError ? err.constraint : undefined;

/** Runs work in one transaction: everything is saved, or nothing is. */
export async function inTransaction<T>(pool: Pool, work: (db: Database) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  // A connection lost between two queries must not crash the server; the next query reports it.
  const ignore = () => {};
  client.on('error', ignore);
  let broken = false;
  try {
    stopIfRequestEnded();
    await client.query('BEGIN READ WRITE');
    const result = await work(client);
    stopIfRequestEnded();
    await client.query('COMMIT');
    return result;
  } catch (err) {
    // Do not wait for a database that does not answer: closing the connection also undoes the work.
    broken = isDatabaseUnavailable(err);
    if (!broken) {
      await client.query('ROLLBACK').catch(() => {
        broken = true;
      });
    }
    throw err;
  } finally {
    client.off('error', ignore);
    client.release(broken);
  }
}

/** Runs one statement that changes something. */
export const write = <Row extends QueryResultRow>(pool: Pool, sql: string, values: unknown[]) =>
  inTransaction(pool, (db) => db.query<Row>(sql, values));

/**
 * A transaction in which nobody else can change this business's setup or book there. Use it for
 * every change to services, staff, hours and days off, so a booking never uses old information.
 */
export function changeBusiness<T>(pool: Pool, businessId: string, work: (db: Database) => Promise<T>): Promise<T> {
  return inTransaction(pool, async (db) => {
    await lockBusiness(db, businessId);
    return work(db);
  });
}

/** Until the end of the transaction, everyone else who wants to change this practice or book there waits. */
export async function lockBusiness(db: Database, businessId: string, missing: ErrorCode = 'BUSINESS_NOT_SET_UP') {
  const { rowCount } = await db.query('SELECT 1 FROM businesses WHERE id = $1 FOR NO KEY UPDATE', [businessId]);
  if (!rowCount) throw new ApiError(missing);
}

/**
 * Makes the bookings of one customer take turns, also at different practices. Always call this
 * before lockBusiness: in the other order, two requests could wait for each other.
 */
export async function lockCustomer(db: Database, customerId: string) {
  const { rowCount } = await db.query('SELECT 1 FROM users WHERE id = $1 FOR NO KEY UPDATE', [customerId]);
  if (!rowCount) throw new ApiError('LOGIN_REQUIRED');
}
