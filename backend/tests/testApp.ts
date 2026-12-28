import { randomUUID } from 'node:crypto';
import type { AddressInfo } from 'node:net';
import pg from 'pg';
import { expect } from 'vitest';
import { createApp, type AppOptions } from '../src/app.js';
import { createToken } from '../src/auth.js';
import { createPool } from '../src/database.js';
import { ERRORS, type ErrorCode } from '../src/errors.js';
import { createHttpServer } from '../src/httpServer.js';
import { testDatabaseUrl } from './testDatabase.js';

export const SECRET = 'test-only-secret-that-is-long-enough';

/** For the tests themselves: unlike the connections of the app, it can always write. */
export const pool = new pg.Pool({ connectionString: testDatabaseUrl() });
const appPool = createPool(testDatabaseUrl());
type HttpServer = ReturnType<typeof createHttpServer>;
const servers: HttpServer[] = [];
/** Every line the apps have logged. */
export const logs: string[] = [];
/** Address of the app started by startDefaultApp. */
export let base: string;

export const startApp = async (options: Partial<AppOptions> = {}) => (await startServer(options)).url;

export async function startServer(options: Partial<AppOptions> = {}, uploadLimitMs?: number) {
  const app = createApp({
    pool: appPool,
    healthPool: options.pool ?? appPool,
    jwtSecret: SECRET,
    authRateLimit: 10_000,
    practiceRateLimit: 10_000,
    trustProxyHops: 0,
    allowLocalOrigins: true,
    log: (line) => logs.push(line),
    ...options,
  });
  const http = createHttpServer(app, uploadLimitMs);
  await http.listen('127.0.0.1', 0, (line) => logs.push(line));
  servers.push(http);
  const { port } = http.server.address() as AddressInfo;
  return { ...http, port, url: `http://127.0.0.1:${port}` };
}

/** Makes everyone else wait who wants to change these tables, or this business, while the work runs. */
export async function whileLocked(what: { tables: string; mode?: string } | 'business', work: () => Promise<void>) {
  const blocker = await pool.connect();
  try {
    await blocker.query('BEGIN');
    await blocker.query(
      what === 'business' ? 'SELECT 1 FROM businesses FOR UPDATE' : `LOCK TABLE ${what.tables} IN ${what.mode ?? 'SHARE'} MODE`,
    );
    await work();
  } finally {
    await blocker.query('ROLLBACK');
    blocker.release();
  }
}

/** Resolves when exactly this many queries wait for a lock. */
export const waitingForLock = (count: number) =>
  expect
    .poll(
      async () => {
        const { rows } = await pool.query(
          "SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
        );
        return rows.length;
      },
      { interval: 10, timeout: 5000 },
    )
    .toBe(count);

/** Makes requests queue up in the given order behind a lock on every business, then lets them go. */
export async function inOrder(...requests: (() => ReturnType<typeof call>)[]) {
  const started: ReturnType<typeof call>[] = [];
  await whileLocked('business', async () => {
    for (const request of requests) {
      started.push(request());
      await waitingForLock(started.length);
    }
  });
  return Promise.all(started);
}

export async function call(method: string, path: string, body?: unknown, headers: Record<string, string> = {}, root = base) {
  const res = await fetch(root + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, headers: res.headers, body: (text ? JSON.parse(text) : undefined) as any };
}

/** What an error answer must look like. INVALID_INPUT may also have fields; nothing else may. */
export const errorBody = (code: ErrorCode) => {
  const error = { code, message: expect.stringMatching(/./), requestId: expect.stringMatching(/^[a-z0-9]{8}$/) };
  return { error: code === 'INVALID_INPUT' ? expect.objectContaining(error) : error };
};

export const dental = { name: 'Smile Dental', address: '1 Main St', timezone: 'Asia/Karachi', currency: 'PKR' };
export const cleaning = { name: 'Cleaning', durationMin: 30, priceCents: 5000 };

export type Api = (method: string, path: string, body?: unknown, root?: string) => ReturnType<typeof call>;

/** Adds a user directly (sign up has its own tests) and returns a function that calls the API as them. */
export async function newUser(role: 'customer' | 'owner'): Promise<Api> {
  const { rows } = await pool.query(
    "INSERT INTO users (name, email, password_hash, role, email_confirmed_at) VALUES ('Test', $1, 'x', $2, now()) RETURNING id",
    [`${randomUUID()}@example.test`, role],
  );
  const headers = { Authorization: `Bearer ${createToken(rows[0].id, SECRET)}` };
  return (method, path, body, root = base) => call(method, `/api${path}`, body, headers, root);
}

export async function newOwner(details = dental): Promise<Api> {
  const api = await newUser('owner');
  expect((await api('POST', '/business', details)).status).toBe(201);
  return api;
}
export const addService = async (api: Api, change = {}) =>
  (await api('POST', '/business/services', { ...cleaning, ...change })).body.service;
export const addStaff = async (api: Api, serviceIds: string[] = [], name = 'Dr. Sara') =>
  (await api('POST', '/business/staff', { name, serviceIds })).body.staffMember;

/** Always the same as UTC; plain "UTC" is not in GET /timezones. */
export const UTC = 'Africa/Abidjan';

type Hours = { weekday: number; startTime: string; endTime: string }[];
export const everyDay = (...periods: string[]): Hours =>
  [0, 1, 2, 3, 4, 5, 6].flatMap((weekday) =>
    periods.map((text) => ({ weekday, startTime: text.slice(0, 5), endTime: text.slice(6) })),
  );

export const setHours = async (owner: Api, staffId: string, workingHours: Hours) =>
  expect((await owner('PUT', `/business/staff/${staffId}/working-hours`, { workingHours })).status).toBe(200);

/** A practice that can be booked: Dr. Sara offers a 60-minute check-up every day. */
export async function newPractice(details = {}, periods = ['09:00-12:00'], durationMin = 60) {
  const owner = await newOwner({ ...dental, ...details });
  const service = await addService(owner, { name: 'Check-up', durationMin });
  const sara = await addStaff(owner, [service.id]);
  await setHours(owner, sara.id, everyDay(...periods));
  const { business } = (await owner('GET', '/business')).body;
  return { owner, service, sara, id: business.id as string, code: business.code as string, currency: business.currency as string };
}
export type Practice = Awaited<ReturnType<typeof newPractice>>;

/** Books Dr. Sara's check-up. */
export const book = (api: Api, practice: Practice, startsAt: string, change = {}, root = base) =>
  api('POST', '/appointments', {
    requestId: randomUUID(),
    practiceId: practice.id,
    serviceId: practice.service.id,
    staffId: practice.sara.id,
    startsAt,
    priceCents: practice.service.priceCents,
    currency: practice.currency,
    durationMin: practice.service.durationMin,
    ...change,
  }, root);

type Answer = { status: number; body: any };

export function expectError(res: Answer, status: number, code: ErrorCode): void {
  expect([res.status, res.body]).toEqual([status, errorBody(code)]);
  expect(ERRORS[code].status).toBe(status);
}

/** Expects INVALID_INPUT for exactly these fields, in this order. */
export function expectFields(res: Answer, ...names: string[]): void {
  expectError(res, 400, 'INVALID_INPUT');
  expect(Object.keys(res.body.error.fields)).toEqual(names);
  expect(Object.values(res.body.error.fields)[0]).toBe(res.body.error.message);
}

export async function startDefaultApp(): Promise<void> {
  base = await startApp();
}

export async function stopApps(): Promise<void> {
  for (const { server } of servers) {
    server.closeAllConnections();
    server.close();
  }
  await Promise.all([pool.end(), appPool.end()]);
}
