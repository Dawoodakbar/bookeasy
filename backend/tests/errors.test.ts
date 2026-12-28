import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';
import jwt from 'jsonwebtoken';
import type { Pool, PoolConfig } from 'pg';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import { changeBusiness, createPool, inTransaction, isDatabaseUnavailable, RULE_ERRORS } from '../src/database.js';
import { ERRORS, type ErrorCode } from '../src/errors.js';
import { describeCause } from '../src/log.js';
import * as timeouts from '../src/timeouts.js';
import { closedPortUrl, databaseBehindCable, fakeDatabase } from './brokenDatabases.js';
import {
  addService,
  addStaff,
  book,
  call,
  cleaning,
  dental,
  expectError,
  expectFields,
  logs,
  newOwner,
  newPractice,
  newUser,
  pool,
  SECRET,
  startApp,
  startDefaultApp,
  stopApps,
  waitingForLock,
  whileLocked,
} from './testApp.js';
import { testDatabaseUrl } from './testDatabase.js';

const sara = { name: 'Sara', email: 'sara@example.test', password: 'correct horse', role: 'customer' };
const signup = (body: unknown, root?: string) => call('POST', '/api/auth/signup', body, {}, root);
const login = (body: unknown, root?: string) => call('POST', '/api/auth/login', body, {}, root);
const lastLog = () => JSON.parse(logs.at(-1)!);

const pools: Pool[] = [];
async function appWith(url: string, options: PoolConfig = {}, requestLimitMs?: number) {
  const own = createPool(url, options);
  own.on('error', () => {});
  pools.push(own);
  return startApp({ pool: own, requestLimitMs });
}

/** An appointment about ten days from now, and two more times that are free. */
async function newBooking() {
  const practice = await newPractice();
  const patient = await newUser('customer');
  const slots = await patient('GET', `/practices/${practice.id}/slots?serviceId=${practice.service.id}&days=14`);
  const [first, ...free] = slots.body.days.slice(10, 13).map((day: any) => day.slots[0].startsAt);
  const { appointment } = (await book(patient, practice, first)).body;
  return { practice, patient, appointment, free: free as string[] };
}

beforeAll(startDefaultApp);
beforeEach(async () => {
  logs.length = 0;
  await pool.query('TRUNCATE users CASCADE');
});
afterEach(async () => {
  for (const own of pools.splice(0)) await Promise.race([own.end(), new Promise((r) => setTimeout(r, 200))]);
});
afterAll(stopApps);

describe('the table in docs/api.md', () => {
  const cancel = async (root?: string, status = 'booked') => {
    const { patient, appointment } = await newBooking();
    await pool.query('UPDATE appointments SET status = $1', [status]);
    return patient('POST', `/appointments/${appointment.id}/cancel`, undefined, root);
  };

  /** One request for each code. TypeScript and the test below refuse a code that has none. */
  const CASES: Record<ErrorCode, () => ReturnType<typeof call>> = {
    INVALID_INPUT: () => signup({}),
    INVALID_JSON: () => signup('{"email":'),
    WRONG_LOGIN: () => login({ email: 'nobody@example.test', password: 'x' }),
    LOGIN_REQUIRED: () => call('GET', '/api/me'),
    SESSION_EXPIRED: () => {
      const token = jwt.sign({}, SECRET, { subject: randomUUID(), issuer: 'bookeasy', expiresIn: -1 });
      return call('GET', '/api/me', undefined, { Authorization: `Bearer ${token}` });
    },
    OWNERS_ONLY: async () => (await newUser('customer'))('GET', '/business'),
    CUSTOMERS_ONLY: async () => (await newUser('owner'))('GET', '/appointments'),
    PATH_NOT_FOUND: () => call('GET', '/api/nothing'),
    BUSINESS_NOT_SET_UP: async () => (await newUser('owner'))('GET', '/business'),
    SERVICE_NOT_FOUND: async () => (await newOwner())('DELETE', `/business/services/${randomUUID()}`),
    STAFF_NOT_FOUND: async () => (await newOwner())('DELETE', `/business/staff/${randomUUID()}`),
    TIME_OFF_NOT_FOUND: async () => {
      const api = await newOwner();
      const { id } = await addStaff(api);
      return api('DELETE', `/business/staff/${id}/time-off/${randomUUID()}`);
    },
    PRACTICE_NOT_FOUND: async () => (await newUser('customer'))('GET', `/practices/${randomUUID()}`),
    APPOINTMENT_NOT_FOUND: async () => (await newUser('customer'))('GET', `/appointments/${randomUUID()}`),
    EMAIL_TAKEN: async () => {
      await signup(sara);
      return signup(sara);
    },
    BUSINESS_EXISTS: async () => (await newOwner())('POST', '/business', dental),
    LIMIT_REACHED: async () => {
      const api = await newOwner();
      await pool.query("INSERT INTO staff (business_id, name) SELECT id, 'S' FROM businesses, generate_series(1, 50)");
      return api('POST', '/business/staff', { name: 'One more', serviceIds: [] });
    },
    HAS_APPOINTMENTS: async () => {
      const { practice } = await newBooking();
      return practice.owner('DELETE', `/business/services/${practice.service.id}`);
    },
    SLOT_TAKEN: async () => {
      const { practice, appointment } = await newBooking();
      return book(await newUser('customer'), practice, appointment.startsAt);
    },
    SERVICE_CHANGED: async () => {
      const { practice, patient, free } = await newBooking();
      return book(patient, practice, free[0]!, { priceCents: 1 });
    },
    TOO_LATE: async () => cancel(await startApp({ now: () => new Date(Date.now() + 14 * 24 * 60 * 60 * 1000) })),
    TOO_EARLY: async () => {
      const { practice, appointment } = await newBooking();
      return practice.owner('PUT', `/business/appointments/${appointment.id}/status`, { status: 'completed' });
    },
    APPOINTMENT_CLOSED: () => cancel(undefined, 'completed'),
    BODY_TOO_LARGE: () => signup({ name: 'a'.repeat(17_000) }),
    RATE_LIMITED: async () => {
      const root = await startApp({ authRateLimit: 1 });
      await login({}, root);
      return login({}, root);
    },
    INTERNAL_ERROR: async () => {
      const broken = { query: () => Promise.reject(new TypeError('a bug')) } as unknown as Pool;
      return login({ email: sara.email, password: 'x' }, await startApp({ pool: broken }));
    },
    DATABASE_UNAVAILABLE: async () => login({ email: sara.email, password: 'x' }, await appWith(await closedPortUrl())),
  };

  const doc = readFileSync(join(import.meta.dirname, '../../docs/api.md'), 'utf8');
  const inDoc = Object.fromEntries(
    [...doc.matchAll(/^\| (\d{3}) \| (`[A-Z_`, ]+`) \|/gm)].flatMap(([, status, codes]) =>
      [...codes!.matchAll(/[A-Z_]+/g)].map(([code]) => [code, Number(status)]),
    ),
  );

  test('has the same codes and statuses as the code, and each one is tested', () => {
    expect(Object.keys(inDoc).length).toBeGreaterThan(20);
    const inCode = Object.fromEntries(Object.entries(ERRORS).map(([code, { status }]) => [code, status]));
    expect(inCode).toEqual(inDoc);
    expect(Object.keys(CASES).sort()).toEqual(Object.keys(inDoc).sort());
  });

  test.each(Object.entries(CASES))('%s', async (code, request) => {
    const res = await request();
    expectError(res, ERRORS[code as ErrorCode].status, code as ErrorCode);
    // One line in the log, for the same request.
    const lines = logs.map((line) => JSON.parse(line)).filter((line) => line.requestId === res.body.error.requestId);
    expect(lines).toHaveLength(1);
    expect(lines[0]).toMatchObject({
      time: expect.stringMatching(/^\d{4}-.*Z$/),
      method: expect.stringMatching(/^[A-Z]+$/),
      path: expect.stringMatching(/^\/api\//),
      status: res.status,
      code,
    });
    expect('cause' in lines[0]).toBe(res.status >= 500);
  });

  test('every answer has its own requestId, and good answers log nothing', async () => {
    const ids = await Promise.all(Array.from({ length: 50 }, async () => (await call('GET', '/api/x')).body.error.requestId));
    expect(new Set(ids).size).toBe(50);
    logs.length = 0;
    expect((await signup(sara)).status).toBe(201);
    expect(logs).toEqual([]);
  });
});

describe('INVALID_INPUT names every wrong field, with its first problem', () => {
  test('sign up and login', async () => {
    const res = await signup({ name: ' ', email: 'nope', password: 'short', role: 'admin', extra: 1 });
    expectFields(res, 'name', 'email', 'password', 'role');
    expect(res.body.error).toMatchObject({
      message: 'Name is required',
      fields: { email: 'Enter a valid email address', password: 'Password must be at least 8 characters' },
    });
    expectFields(await signup({ ...sara, email: 'nope' }), 'email');
    expectFields(await signup(undefined), 'name', 'email', 'password', 'role');
    expectFields(await login({}), 'email', 'password');
    // Too long and also a control character: only the first problem.
    const long = await signup({ ...sara, name: `${'a'.repeat(101)}\u0000` });
    expect(long.body.error.fields).toEqual({ name: 'Name must be at most 100 characters' });
  });

  test('business, including the timezone', async () => {
    const api = await newUser('owner');
    expectFields(await api('POST', '/business', { timezone: 'Mars/Base' }), 'name', 'address', 'timezone', 'currency');
    expectFields(await api('POST', '/business', { ...dental, timezone: 'Mars/Base' }), 'timezone');
    expectFields(await api('POST', '/business', { ...dental, name: '', timezone: 'Mars/Base' }), 'name', 'timezone');
  });

  test('services and staff, including services that do not exist', async () => {
    const api = await newOwner();
    expectFields(await api('POST', '/business/services', {}), 'name', 'durationMin', 'priceCents');
    const { id } = await addStaff(api);
    for (const [method, path] of [['POST', '/business/staff'], ['PUT', `/business/staff/${id}`]] as const) {
      expectFields(await api(method, path, { serviceIds: [randomUUID()] }), 'name', 'serviceIds');
      expectFields(await api(method, path, { name: '', serviceIds: ['nope'] }), 'name', 'serviceIds');
      expectFields(await api(method, path, { name: 'A', serviceIds: [randomUUID()] }), 'serviceIds');
    }
  });

  test('working hours use the top-level name', async () => {
    const api = await newOwner();
    const path = `/business/staff/${(await addStaff(api)).id}/working-hours`;
    const bad = { weekday: 9, startTime: 'x', endTime: 'y' };
    expectFields(await api('PUT', path, { workingHours: [bad, bad] }), 'workingHours');
  });

  test('days off, also when only one date can be read', async () => {
    const api = await newOwner();
    const path = `/business/staff/${(await addStaff(api)).id}/time-off`;
    expectFields(await api('POST', path, {}), 'startDate', 'endDate');
    expectFields(await api('POST', path, { startDate: 'x', endDate: '2020-01-01' }), 'startDate', 'endDate');
    const backwards = await api('POST', path, { startDate: '2020-02-01', endDate: '2020-01-01' });
    expectFields(backwards, 'endDate');
    expect(backwards.body.error.message).toBe('End date must not be before start date');
  });

  test('queries', async () => {
    const api = await newUser('customer');
    expectFields(await api('GET', '/practices?search=a&search=b'), 'search');
    const slots = `/practices/${randomUUID()}/slots`;
    expectFields(await api('GET', `${slots}?staffId=x&from=x&days=x`), 'serviceId', 'staffId', 'from', 'days');
    expectFields(await api('GET', `${slots}?from=9999-12-31&days=2`), 'serviceId', 'from');
  });

  test('a problem that belongs to no field has no fields', async () => {
    const res = await signup([]);
    expectError(res, 400, 'INVALID_INPUT');
    expect(res.body.error).not.toHaveProperty('fields');
  });
});

describe('what the JSON reader refuses', () => {
  const send = async (body: string, headers: Record<string, string>) => {
    const root = await startApp();
    const res = await fetch(`${root}/api/auth/login`, { method: 'POST', body, headers });
    return { status: res.status, body: await res.json() };
  };
  const json = { 'Content-Type': 'application/json' };

  test.each<[string, string, Record<string, string>]>([
    ['broken JSON', '{"email":"sara@example.test"', json],
    ['a plain value', '"hello"', json],
    ['null', 'null', json],
    ['another content type', 'email=a', { 'Content-Type': 'text/plain' }],
    ['an unknown charset', '{}', { 'Content-Type': 'application/json; charset=nope' }],
    ['an unknown encoding', '{}', { ...json, 'Content-Encoding': 'nope' }],
    ['a broken encoding', '{}', { ...json, 'Content-Encoding': 'gzip' }],
  ])('%s gives INVALID_JSON', async (_name, body, headers) => {
    expectError(await send(body, headers), 400, 'INVALID_JSON');
    expect(logs.join()).not.toContain('sara');
  });

  test('16 KB is still read, one byte more is not', async () => {
    const body = (size: number) => `{"x":"${'a'.repeat(size - 8)}"}`;
    expectError(await send(body(16 * 1024), json), 400, 'INVALID_INPUT');
    expectError(await send(body(16 * 1024 + 1), json), 413, 'BODY_TOO_LARGE');
  });
});

describe('when the database is unavailable', () => {
  test.each(['53300', '53100', '57P01', '57P03', '08006'])('PostgreSQL answers %s', async (state) => {
    const database = await fakeDatabase(state);
    const root = await appWith(database.url);
    expectError(await login({ email: sara.email, password: 'x' }, root), 503, 'DATABASE_UNAVAILABLE');
    expect(lastLog().cause).toContain(state);
    database.close();
  });

  test.each(['3D000', '28P01', '42P01'])('PostgreSQL answers %s, which waiting cannot solve', async (state) => {
    const database = await fakeDatabase(state);
    expectError(await login({ email: sara.email, password: 'x' }, await appWith(database.url)), 500, 'INTERNAL_ERROR');
    expect(lastLog().cause).toContain(state);
    database.close();
  });

  test('works again by itself when the database returns', async () => {
    await signup(sara);
    const cable = await databaseBehindCable();
    const root = await appWith(cable.url);
    const health = () => call('GET', '/api/health', undefined, {}, root);
    expect((await login(sara, root)).status).toBe(200);
    cable.cut();
    for (let i = 0; i < 3; i++) expectError(await login(sara, root), 503, 'DATABASE_UNAVAILABLE');
    expectError(await health(), 503, 'DATABASE_UNAVAILABLE');
    await cable.repair();
    expect((await login(sara, root)).status).toBe(200);
    expect((await health()).body).toEqual({ status: 'ok' });
    cable.cut();
  });

  test('the time limits fit together, and end before the app stops waiting after 15 seconds', () => {
    const { DATABASE_LIMITS: db, HEALTH_LIMITS: health } = timeouts;
    const inOrder = [
      0, db.lock_timeout, db.connectionTimeoutMillis, db.statement_timeout, db.query_timeout,
      timeouts.REQUEST_LIMIT_MS, timeouts.NORMAL_STOP_MS, 15_000,
    ];
    for (const [i, limit] of inOrder.slice(1).entries()) expect(limit).toBeGreaterThan(inOrder[i]!);
    expect(health.connectionTimeoutMillis + health.query_timeout).toBeLessThanOrEqual(3000);
    expect(timeouts.CRASH_STOP_MS).toBeLessThanOrEqual(5000);
    const own = createPool(testDatabaseUrl());
    pools.push(own);
    expect(own.options).toMatchObject(db);
  });

  test('a database that never answers gives 503', async () => {
    const short = { connectionTimeoutMillis: 200, query_timeout: 200 };
    const silent = await fakeDatabase();
    const cable = await databaseBehindCable();
    // Waits for a new connection, and waits for an answer on one that worked before.
    const neverConnects = await appWith(silent.url, short);
    const stopsAnswering = await appWith(cable.url, short);
    expectError(await login(sara, stopsAnswering), 401, 'WRONG_LOGIN');
    cable.block(true);
    for (const root of [neverConnects, stopsAnswering]) {
      expectError(await login(sara, root), 503, 'DATABASE_UNAVAILABLE');
      expectError(await call('GET', '/api/health', undefined, {}, root), 503, 'DATABASE_UNAVAILABLE');
    }
    cable.block(false);
    expectError(await login(sara, stopsAnswering), 401, 'WRONG_LOGIN');
    cable.cut();
    silent.close();
  });

  test('two changes that wait for each other: PostgreSQL stops one, which can be tried again', async () => {
    const own = createPool(testDatabaseUrl());
    pools.push(own);
    await Promise.all(['a', 'b'].map(() => newOwner()));
    const { rows } = await pool.query('SELECT id FROM businesses');
    const [a, b] = rows.map((row) => row.id);
    let ready = 0;
    let bothReady = () => {};
    const both = new Promise<void>((resolve) => (bothReady = resolve));
    const lockBoth = (first: string, second: string) =>
      changeBusiness(own, first, async (db) => {
        if (++ready === 2) bothReady();
        await both;
        await db.query('SELECT 1 FROM businesses WHERE id = $1 FOR UPDATE', [second]);
      });
    const results = await Promise.allSettled([lockBoth(a, b), lockBoth(b, a)]);
    const failed = results.filter((result) => result.status === 'rejected');
    expect(failed).toHaveLength(1);
    expect(failed[0]!.reason.code).toBe('40P01');
    expect(isDatabaseUnavailable(failed[0]!.reason)).toBe(true);
  });

  test('a query that takes too long', async () => {
    const api = await newOwner();
    const root = await appWith(testDatabaseUrl(), { statement_timeout: 200, max: 1 });
    await whileLocked('business', async () => {
      expectError(await api('POST', '/business/services', cleaning, root), 503, 'DATABASE_UNAVAILABLE');
      expect(lastLog().cause).toContain('57014');
    });
    // Nothing was saved, and the only connection of this app is usable again.
    expect((await api('GET', '/business/services', undefined, root)).body).toEqual({ services: [] });
    expect((await api('POST', '/business/services', cleaning, root)).status).toBe(201);
  });

  test('after the answer "took too long", nothing is saved any more, whatever was being changed', async () => {
    const api = await newOwner();
    const newcomer = await newUser('owner');
    const service = await addService(api);
    const { id } = await addStaff(api, [service.id]);
    const staff = `/business/staff/${id}`;
    const days = { startDate: '2099-01-01', endDate: '2099-01-02' };
    const { daysOff } = (await api('POST', `${staff}/time-off`, days)).body;
    const { practice, patient, appointment, free } = await newBooking();
    const requestId = randomUUID();
    const everything = async () =>
      (
        await pool.query(
          `SELECT json_build_array(
             (SELECT json_agg(t ORDER BY id) FROM users t), (SELECT json_agg(t ORDER BY id) FROM businesses t),
             (SELECT json_agg(t ORDER BY id) FROM services t), (SELECT json_agg(t ORDER BY id) FROM staff t),
             (SELECT json_agg(t) FROM staff_services t), (SELECT json_agg(t ORDER BY id) FROM time_off t),
             (SELECT json_agg(t ORDER BY id) FROM working_hours t), (SELECT json_agg(t ORDER BY id) FROM appointments t)) AS all`,
        )
      ).rows[0].all;

    const hours = { workingHours: [{ weekday: 1, startTime: '09:00', endTime: '10:00' }] };
    const changes: ((root: string) => ReturnType<typeof call>)[] = [
      (root) => signup(sara, root),
      (root) => newcomer('POST', '/business', dental, root),
      (root) => api('PUT', '/business', { ...dental, name: 'New' }, root),
      (root) => api('POST', '/business/services', cleaning, root),
      (root) => api('PUT', `/business/services/${service.id}`, { ...cleaning, name: 'New' }, root),
      (root) => api('POST', '/business/staff', { name: 'New', serviceIds: [] }, root),
      (root) => api('PUT', staff, { name: 'New', serviceIds: [] }, root),
      (root) => api('PUT', `${staff}/working-hours`, hours, root),
      (root) => api('POST', `${staff}/time-off`, days, root),
      (root) => api('DELETE', `${staff}/time-off/${daysOff.id}`, undefined, root),
      (root) => api('DELETE', `/business/services/${service.id}`, undefined, root),
      (root) => api('DELETE', staff, undefined, root),
      (root) => book(patient, practice, free[0]!, { requestId }, root),
      (root) => patient('PUT', `/appointments/${appointment.id}`, { staffId: null, startsAt: free[1] }, root),
      (root) => patient('POST', `/appointments/${appointment.id}/cancel`, undefined, root),
    ];
    const root = await appWith(testDatabaseUrl(), { max: changes.length }, 400);
    const own = pools.at(-1)!;
    const before = await everything();
    logs.length = 0;
    await whileLocked({ tables: 'users, businesses, services, staff, staff_services, time_off, working_hours, appointments' }, async () => {
      const answers = Promise.all(changes.map((change) => change(root)));
      await waitingForLock(changes.length);
      for (const res of await answers) expectError(res, 503, 'DATABASE_UNAVAILABLE');
      expect(lastLog().cause).toContain('The request took too long');
    });
    // The lock is gone, so all of them now go on, long before any database limit.
    await expect.poll(() => [own.waitingCount, own.totalCount - own.idleCount]).toEqual([0, 0]);
    expect(await everything()).toEqual(before);
    expect(logs).toHaveLength(changes.length);
    // Without the lock each one does save something, so the check above means something.
    for (const change of changes) {
      const previous = await everything();
      expect((await change(root)).status).toBeLessThan(300);
      expect(await everything()).not.toEqual(previous);
    }
  });

  test('a change that forgets to use a transaction fails, so it cannot skip that check', async () => {
    const own = createPool(testDatabaseUrl());
    pools.push(own);
    await expect(own.query('DELETE FROM users')).rejects.toMatchObject({ code: '25006' });
  });

  test('all connections in use, while the health check still sees that the database works', async () => {
    const own = createPool(testDatabaseUrl(), { max: 1, connectionTimeoutMillis: 200 });
    const healthPool = createPool(testDatabaseUrl(), timeouts.HEALTH_LIMITS);
    pools.push(own, healthPool);
    const root = await startApp({ pool: own, healthPool });
    const busy = await own.connect();
    expectError(await login(sara, root), 503, 'DATABASE_UNAVAILABLE');
    expect(lastLog().cause).toContain('timeout exceeded when trying to connect');
    const checks = await Promise.all(Array.from({ length: 30 }, () => call('GET', '/api/health', undefined, {}, root)));
    for (const res of checks) expect(res.status).toBe(200);
    busy.release();
    expectError(await login(sara, root), 401, 'WRONG_LOGIN');
  });

  test('when saves of one business hold every connection, other people are still served in time', async () => {
    const api = await newOwner();
    // The real limits, ten times shorter.
    const root = await appWith(testDatabaseUrl(), { max: 5, lock_timeout: 200, connectionTimeoutMillis: 300 });
    await whileLocked('business', async () => {
      const saves = Promise.all(Array.from({ length: 5 }, () => api('POST', '/business/services', cleaning, root)));
      await waitingForLock(5);
      expectError(await login(sara, root), 401, 'WRONG_LOGIN');
      for (const res of await saves) expectError(res, 503, 'DATABASE_UNAVAILABLE');
      expect(lastLog().cause ?? logs.join()).toContain('55P03');
    });
    expect((await api('GET', '/business/services', undefined, root)).body).toEqual({ services: [] });
  });

  test('when the answer to a save is lost, it may have been saved, and the message does not deny it', async () => {
    const api = await newOwner();
    const cable = await databaseBehindCable();
    const root = await appWith(cable.url);
    cable.cutAfter((sent) => sent.includes('COMMIT'));
    const res = await api('POST', '/business/services', cleaning, root);
    expectError(res, 503, 'DATABASE_UNAVAILABLE');
    expect(res.body.error.message).toContain('check it first');
    expect(res.body.error.message).not.toMatch(/not saved|nothing/i);
    await expect.poll(async () => (await api('GET', '/business/services')).body.services).toHaveLength(1);
    cable.cut();
  });

  test('a connection that is lost inside a transaction does not go back to the pool', async () => {
    await appWith(testDatabaseUrl());
    const own = pools.at(-1)!;
    const work = inTransaction(own, async (db) => {
      const { rows } = await db.query('SELECT pg_backend_pid() AS pid');
      await pool.query('SELECT pg_terminate_backend($1)', [rows[0].pid]);
      await db.query('SELECT 1');
    });
    const err = await work.catch((e: unknown) => e);
    expect(isDatabaseUnavailable(err)).toBe(true);
    expect(own.totalCount).toBe(0);
  });
});

describe('database rules', () => {
  /** Rules that input checks, or a lock, already guarantee. Breaking one is a bug, so a 500. */
  const NEVER_BROKEN = [
    /_pkey$/, 'users_role_check', 'businesses_code_check', 'businesses_code_key',
    'services_duration_min_check', 'services_price_cents_check', 'working_hours_weekday_check', 'working_hours_check',
    'time_off_check',
    'appointments_status_check', 'appointments_check', 'appointments_check1', 'appointments_price_cents_check',
    // Booking locks the customer and the practice, and staff and services are never deleted.
    'emails_check', 'emails_kind_check', 'emails_status_check', 'emails_reminder_once', // Repeats are ignored.
    'emails_appointment_id_fkey', 'emails_old_staff_id_fkey',
    'businesses_owner_id_fkey', 'emails_code_id_fkey', 'account_codes_purpose_check', 'account_codes_user_id_fkey', 'users_deleted_is_empty',
    'appointments_request_key', 'appointments_customer_id_fkey', 'appointments_staff_id_fkey', 'appointments_service_id_fkey',
  ];

  test('each one is either translated or known to be unbreakable', async () => {
    const { rows } = await pool.query(
      `SELECT conname AS name FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND contype <> 'n'
       UNION SELECT indexrelid::regclass::text FROM pg_index JOIN pg_class ON pg_class.oid = indrelid
       WHERE indisunique AND relnamespace = 'public'::regnamespace`,
    );
    const names: string[] = rows.map((row) => row.name);
    const safe = (name: string) => NEVER_BROKEN.some((rule) => (typeof rule === 'string' ? rule === name : rule.test(name)));
    expect(names.filter((name) => !RULE_ERRORS[name] && !safe(name))).toEqual([]);
    expect(Object.keys(RULE_ERRORS).filter((name) => !names.includes(name))).toEqual([]);
  });

  /** Lets another change slip in just before the query that contains this text. */
  function withRace(text: string, change: string) {
    const own = createPool(testDatabaseUrl());
    pools.push(own);
    own.on('connect', (client) => {
      const query = client.query.bind(client) as (...args: unknown[]) => unknown;
      let done = false;
      client.query = ((...args: unknown[]) => {
        if (done || !String(args[0]).includes(text)) return query(...args);
        done = true;
        return pool.query(change).then(() => query(...args));
      }) as never;
    });
    return startApp({ pool: own });
  }

  test('the account is deleted while its business is being created', async () => {
    const api = await newUser('owner');
    const root = await withRace('BEGIN', 'TRUNCATE users CASCADE');
    expectError(await api('POST', '/business', dental, root), 401, 'LOGIN_REQUIRED');
  });

  test('the business is deleted while something is added to it or changed', async () => {
    for (const [method, path, body, moment] of [
      ['POST', '/business/services', cleaning, 'BEGIN'],
      ['POST', '/business/staff', { name: 'A', serviceIds: [] }, 'BEGIN'],
      ['PUT', '/business/staff/:id', { name: 'B', serviceIds: [] }, 'BEGIN'],
      ['PUT', '/business', dental, 'UPDATE businesses'],
    ] as const) {
      const api = await newOwner();
      const { id } = await addStaff(api);
      const root = await withRace(moment, 'TRUNCATE businesses CASCADE');
      expectError(await api(method, path.replace(':id', id), body, root), 404, 'BUSINESS_NOT_SET_UP');
    }
  });

  test('the customer or the practice is deleted just before booking, moving or cancelling', async () => {
    for (const [table, code] of [['users', 'LOGIN_REQUIRED'], ['businesses', 'PRACTICE_NOT_FOUND']] as const) {
      const { practice, patient, appointment, free } = await newBooking();
      const root = () => withRace('BEGIN', `TRUNCATE ${table} CASCADE`);
      expectError(await book(patient, practice, free[0]!, {}, await root()), ERRORS[code].status, code);
      if (table === 'users') continue;
      const path = `/appointments/${appointment.id}`;
      expectError(await patient('PUT', path, { staffId: null, startsAt: free[0] }, await root()), 404, 'APPOINTMENT_NOT_FOUND');
      expectError(await patient('POST', `${path}/cancel`, undefined, await root()), 404, 'APPOINTMENT_NOT_FOUND');
    }
  });

  test('a service is archived between the check and the save', async () => {
    const api = await newOwner();
    const service = await addService(api);
    const root = await withRace('BEGIN', 'UPDATE services SET archived_at = now()');
    expectFields(await api('POST', '/business/staff', { name: 'A', serviceIds: [service.id] }, root), 'serviceIds');
  });
});

describe('nothing private in answers or logs', () => {
  test('a broken database rule whose PostgreSQL message contains the whole row', async () => {
    await pool.query("ALTER TABLE users ADD CONSTRAINT test_only CHECK (name <> 'Leaky Name')");
    try {
      const res = await signup({ ...sara, name: 'Leaky Name' });
      expectError(res, 500, 'INTERNAL_ERROR');
      expect(lastLog().cause).toMatch(/^PostgreSQL 23514, table users, constraint test_only/);
      for (const text of [JSON.stringify(res.body), logs.join()]) {
        for (const secret of ['Leaky', sara.email, sara.password, 'argon2', 'INSERT', 'Failing row']) {
          expect(text).not.toContain(secret);
        }
      }
      expect(JSON.stringify(res.body)).not.toMatch(/PostgreSQL|constraint|\.ts/);
    } finally {
      await pool.query('ALTER TABLE users DROP CONSTRAINT test_only');
    }
  });

  test('a bug whose message repeats what was typed, over several lines', async () => {
    const broken = {
      query: () => Promise.reject(new Error(`bad value ${sara.email}\n    at ${sara.email} (/x/y.ts:1:2)`)),
    } as unknown as Pool;
    const res = await login({ email: sara.email, password: 'typed-secret' }, await startApp({ pool: broken }));
    expectError(res, 500, 'INTERNAL_ERROR');
    expect(lastLog().cause).toMatch(/^Error, at .*errors\.test\.ts:\d+:\d+/);
    expect(logs.join() + JSON.stringify(res.body)).not.toMatch(/sara|typed-secret|bad value/);
    expect(logs[0]).not.toContain('\n');
  });

  test('query values and tokens', async () => {
    const token = 'secret-token-value';
    await call('GET', '/api/practices?search=private-search', undefined, { Authorization: `Bearer ${token}` });
    expect(lastLog()).toMatchObject({ path: '/api/practices', code: 'LOGIN_REQUIRED' });
    expect(logs.join()).not.toMatch(/private-search|secret-token/);
  });

  test('causes of causes, and things thrown that are not errors', () => {
    const inner = Object.assign(new Error('sara@example.test'), { code: 'EOTHER' });
    const text = describeCause(new Error('outer sara', { cause: inner }));
    expect(text).toContain('because of Error EOTHER');
    expect(text).not.toContain('sara');
    expect(describeCause('sara')).not.toContain('sara');
    expect(describeCause(undefined)).toContain('undefined');
  });
});

test('errors can be read by the browser app, with Retry-After in whole seconds', async () => {
  const root = await startApp({ authRateLimit: 1 });
  const headers = { Origin: 'http://localhost:5555' };
  for (const [method, path, body] of [
    ['GET', '/api/nothing', undefined],
    ['POST', '/api/auth/login', '{'],
    ['POST', '/api/auth/login', {}],
  ] as const) {
    const res = await call(method, path, body, headers, root);
    expect(res.status).toBeGreaterThanOrEqual(400);
    expect(res.headers.get('access-control-allow-origin')).toBe(headers.Origin);
    if (res.status === 429) expect(res.headers.get('retry-after')).toMatch(/^[1-9]\d*$/);
  }
  const limited = await call('POST', '/api/auth/login', {}, headers, root);
  expectError(limited, 429, 'RATE_LIMITED');
  expect(limited.headers.get('retry-after')).toMatch(/^[1-9]\d*$/);
  expect(limited.headers.get('access-control-expose-headers')).toContain('Retry-After');
});

test('GET /health needs no login', async () => {
  expect(await call('GET', '/api/health')).toMatchObject({ status: 200, body: { status: 'ok' } });
});
