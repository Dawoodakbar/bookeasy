import { randomUUID } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import { createToken } from '../src/auth.js';
import { base, call, errorBody, pool, SECRET, startApp, startDefaultApp, stopApps } from './testApp.js';

const dental = { name: 'Smile Dental', address: '1 Main St', timezone: 'Asia/Karachi', currency: 'PKR' };
const cleaning = { name: 'Cleaning', durationMin: 30, priceCents: 5000 };
const week = [{ weekday: 1, startTime: '09:00', endTime: '17:00' }];
const farOff = { startDate: '2090-01-01', endDate: '2090-01-02' };

type Api = (method: string, path: string, body?: unknown, root?: string) => ReturnType<typeof call>;

/** Adds a user directly (sign up has its own tests) and returns a function that calls the API as them. */
async function newUser(role: 'customer' | 'owner'): Promise<Api> {
  const { rows } = await pool.query(
    "INSERT INTO users (name, email, password_hash, role) VALUES ('Test', $1, 'x', $2) RETURNING id",
    [`${randomUUID()}@example.test`, role],
  );
  const headers = { Authorization: `Bearer ${createToken(rows[0].id, SECRET)}` };
  return (method, path, body, root = base) => call(method, `/api${path}`, body, headers, root);
}

async function newOwner(details = dental): Promise<Api> {
  const api = await newUser('owner');
  expect((await api('POST', '/business', details)).status).toBe(201);
  return api;
}
const addService = async (api: Api, change = {}) =>
  (await api('POST', '/business/services', { ...cleaning, ...change })).body.service;
const addStaff = async (api: Api, serviceIds: string[] = [], name = 'Dr. Sara') =>
  (await api('POST', '/business/staff', { name, serviceIds })).body.staffMember;

const expectError = (res: { status: number; body: unknown }, status: number, code: string) =>
  expect([res.status, res.body]).toEqual([status, errorBody(code)]);

/** Waits until this many database connections are waiting for a lock. */
async function waitForBlocked(count: number) {
  for (let i = 0; i < 200; i++) {
    const { rows } = await pool.query(
      "SELECT count(*)::int AS n FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
    );
    if (rows[0].n >= count) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  throw new Error(`Never saw ${count} waiting requests`);
}

/** Makes requests queue up in the given order behind a lock on every business, then lets them go. */
async function inOrder(...requests: (() => ReturnType<typeof call>)[]) {
  const blocker = await pool.connect();
  const started: ReturnType<typeof call>[] = [];
  try {
    await blocker.query('BEGIN');
    await blocker.query('SELECT 1 FROM businesses FOR NO KEY UPDATE');
    for (const request of requests) {
      started.push(request());
      await waitForBlocked(started.length);
    }
  } finally {
    await blocker.query('ROLLBACK');
    blocker.release();
  }
  return Promise.all(started);
}

beforeAll(startDefaultApp);
beforeEach(() => pool.query('TRUNCATE users CASCADE'));
afterAll(stopApps);

const X = randomUUID();
const PATHS: [string, string, unknown?][] = [
  ['GET', '/business'],
  ['PUT', '/business', dental],
  ['GET', '/business/services'],
  ['POST', '/business/services', cleaning],
  ['PUT', `/business/services/${X}`, cleaning],
  ['DELETE', `/business/services/${X}`],
  ['GET', '/business/staff'],
  ['POST', '/business/staff', { name: 'A', serviceIds: [] }],
  ['PUT', `/business/staff/${X}`, { name: 'A', serviceIds: [] }],
  ['DELETE', `/business/staff/${X}`],
  ['GET', `/business/staff/${X}/working-hours`],
  ['PUT', `/business/staff/${X}/working-hours`, { workingHours: [] }],
  ['GET', `/business/staff/${X}/time-off`],
  ['POST', `/business/staff/${X}/time-off`, farOff],
  ['DELETE', `/business/staff/${X}/time-off/${X}`],
];

describe('access', () => {
  test.each([...PATHS, ['POST', '/business', dental], ['GET', '/timezones']] as typeof PATHS)(
    '%s %s needs a token',
    async (method, path, body) => {
      expectError(await call(method, `/api${path}`, body), 401, 'UNAUTHORIZED');
    },
  );

  test('a customer gets 403 everywhere under /business', async () => {
    const customer = await newUser('customer');
    for (const [method, path, body] of [...PATHS, ['POST', '/business', dental] as const]) {
      expectError(await customer(method, path, body), 403, 'FORBIDDEN');
    }
    expectError(await customer('POST', '/business', {}), 403, 'FORBIDDEN');
  });

  test('an owner without a business gets 404 everywhere except POST /business', async () => {
    const owner = await newUser('owner');
    for (const [method, path, body] of PATHS) {
      expectError(await owner(method, path, body), 404, 'NOT_FOUND');
    }
  });

  // Each entry builds the path for a staff, service or time-off ID and is tried with every kind of bad ID.
  type Ids = { staff: string; service: string; timeOff: string };
  const ID_PATHS: [string, keyof Ids, (ids: Ids) => string, unknown?][] = [
    ['PUT', 'service', (i) => `/services/${i.service}`, { ...cleaning, name: 'Hacked' }],
    ['DELETE', 'service', (i) => `/services/${i.service}`],
    ['PUT', 'staff', (i) => `/staff/${i.staff}`, { name: 'Hacked', serviceIds: [] }],
    ['DELETE', 'staff', (i) => `/staff/${i.staff}`],
    ['GET', 'staff', (i) => `/staff/${i.staff}/working-hours`],
    ['PUT', 'staff', (i) => `/staff/${i.staff}/working-hours`, { workingHours: [] }],
    ['GET', 'staff', (i) => `/staff/${i.staff}/time-off`],
    ['POST', 'staff', (i) => `/staff/${i.staff}/time-off`, farOff],
    ['DELETE', 'staff', (i) => `/staff/${i.staff}/time-off/${i.timeOff}`],
    ['DELETE', 'timeOff', (i) => `/staff/${i.staff}/time-off/${i.timeOff}`],
  ];

  async function fullBusiness() {
    const api = await newOwner();
    const service = (await addService(api)).id as string;
    const staff = (await addStaff(api, [service])).id as string;
    await api('PUT', `/business/staff/${staff}/working-hours`, { workingHours: week });
    const timeOff = (await api('POST', `/business/staff/${staff}/time-off`, farOff)).body.daysOff.id as string;
    return { api, ids: { staff, service, timeOff } };
  }
  const everything = async () =>
    Promise.all(
      ['services', 'staff', 'staff_services', 'working_hours', 'time_off'].map(
        async (table) => (await pool.query(`SELECT * FROM ${table} ORDER BY 1, 2`)).rows,
      ),
    );

  test.each(ID_PATHS)('%s with a bad %s ID gives 404 and changes nothing: %s', async (method, kind, path, body) => {
    const mine = await fullBusiness();
    const other = await fullBusiness();
    const before = await everything();
    const bad = [other.ids[kind], randomUUID(), 'nope', '1', `${mine.ids[kind]}x`, '%00', '%zz', "'--"];
    for (const id of bad) {
      expectError(await mine.api(method, `/business${path({ ...mine.ids, [kind]: id })}`, body), 404, 'NOT_FOUND');
    }
    // Everything on the path belongs to the other owner.
    expectError(await mine.api(method, `/business${path(other.ids)}`, body), 404, 'NOT_FOUND');
    expect(await everything()).toEqual(before);
  });

  test('a time-off ID of a colleague does not work under another staff member', async () => {
    const { api, ids } = await fullBusiness();
    const colleague = await addStaff(api, [], 'Dr. Lee');
    expectError(await api('DELETE', `/business/staff/${colleague.id}/time-off/${ids.timeOff}`), 404, 'NOT_FOUND');
  });

  test.each(ID_PATHS.filter(([, kind]) => kind !== 'timeOff'))(
    '%s with an archived %s gives 404',
    async (method, kind, path, body) => {
      const { api, ids } = await fullBusiness();
      const folder = kind === 'staff' ? 'staff' : 'services';
      expect((await api('DELETE', `/business/${folder}/${ids[kind]}`)).status).toBe(204);
      expectError(await api(method, `/business${path(ids)}`, body), 404, 'NOT_FOUND');
    },
  );

  test("lists show only the owner's own data", async () => {
    await fullBusiness();
    const empty = await newOwner();
    expect((await empty('GET', '/business/services')).body).toEqual({ services: [] });
    expect((await empty('GET', '/business/staff')).body).toEqual({ staff: [] });
  });
});

describe('GET /timezones', () => {
  test('lists timezones for any logged-in user, all usable by PostgreSQL', async () => {
    const { status, body } = await (await newUser('customer'))('GET', '/timezones');
    expect(status).toBe(200);
    expect(body.timezones).toContain('Asia/Karachi');
    expect(body.timezones.length).toBeGreaterThan(300);
    for (const zone of body.timezones) await pool.query('SELECT now() AT TIME ZONE $1', [zone]);
  });

  test('leaves out a timezone PostgreSQL does not have', async () => {
    const { timezoneList } = await import('../src/timezones.js');
    const fakePool = { query: async () => ({ rows: [{ name: 'Asia/Karachi' }, { name: 'Mars/Base' }] }) };
    expect(await timezoneList(fakePool as never)()).toEqual(['Asia/Karachi']);
  });
});

describe('business', () => {
  test('create, read and replace', async () => {
    const api = await newUser('owner');
    const created = await api('POST', '/business', { ...dental, name: '  Smile Dental ' });
    expect(created.status).toBe(201);
    expect(created.body).toEqual({ business: { id: expect.any(String), ...dental } });
    expect(await api('GET', '/business')).toMatchObject({ status: 200, body: created.body });

    const change = { name: 'New', address: 'Floor 2\nRoad 5', timezone: 'Europe/London', currency: 'GBP' };
    const updated = await api('PUT', '/business', change);
    expect([updated.status, updated.body]).toEqual([200, { business: { id: created.body.business.id, ...change } }]);
    expect((await api('GET', '/business')).body).toEqual(updated.body);
  });

  test("changing one business leaves another owner's alone", async () => {
    const [a, b] = [await newOwner(), await newOwner()];
    await a('PUT', '/business', { ...dental, name: 'Changed' });
    expect((await b('GET', '/business')).body.business.name).toBe(dental.name);
  });

  test('a second business gives 409', async () => {
    expectError(await (await newOwner())('POST', '/business', dental), 409, 'BUSINESS_EXISTS');
  });

  test('two requests at the same moment: one 201 and one 409', async () => {
    const api = await newUser('owner');
    const results = await Promise.all([api('POST', '/business', dental), api('POST', '/business', dental)]);
    expect(results.map((r) => r.status).sort()).toEqual([201, 409]);
    expectError(results.find((r) => r.status === 409)!, 409, 'BUSINESS_EXISTS');
  });

  test.each([
    [{ name: ' ' }],
    [{ name: 'a'.repeat(101) }],
    [{ address: undefined }],
    [{ address: '  ' }],
    [{ address: 'a'.repeat(201) }],
    [{ address: 'a\u0000b' }],
    [{ timezone: 'Mars/Base' }],
    [{ timezone: 'asia/karachi' }],
    [{ timezone: undefined }],
    [{ currency: 'pkr' }],
    [{ currency: 'JPY' }],
  ])('POST and PUT reject %j', async (change) => {
    const newcomer = await newUser('owner');
    expectError(await newcomer('POST', '/business', { ...dental, ...change }), 400, 'INVALID_INPUT');
    expectError(await newcomer('GET', '/business'), 404, 'NOT_FOUND');
    const owner = await newOwner();
    expectError(await owner('PUT', '/business', { ...dental, ...change }), 400, 'INVALID_INPUT');
    expect((await owner('GET', '/business')).body.business).toMatchObject(dental);
  });

  test('accepts the longest name and address', async () => {
    await newOwner({ ...dental, name: 'a'.repeat(100), address: 'a'.repeat(200) });
  });
});

describe('services', () => {
  test('create, list by name, replace and archive', async () => {
    const api = await newOwner();
    const created = await api('POST', '/business/services', { ...cleaning, name: ' whitening ' });
    expect(created.status).toBe(201);
    const whitening = { id: expect.any(String), ...cleaning, name: 'whitening' };
    expect(created.body).toEqual({ service: whitening });
    const filling = await addService(api, { name: 'Filling' });
    const xray = await addService(api, { name: 'X-ray' });
    const list = async () => (await api('GET', '/business/services')).body.services.map((s: any) => s.name);
    expect(await list()).toEqual(['Filling', 'whitening', 'X-ray']);

    const change = { name: 'Big filling', durationMin: 60, priceCents: 0 };
    const updated = await api('PUT', `/business/services/${filling.id}`, change);
    expect([updated.status, updated.body]).toEqual([200, { service: { id: filling.id, ...change } }]);

    const removed = await api('DELETE', `/business/services/${xray.id}`);
    expect([removed.status, removed.body]).toEqual([204, undefined]);
    expect(await list()).toEqual(['Big filling', 'whitening']);
    const { rows } = await pool.query('SELECT archived_at FROM services WHERE id = $1', [xray.id]);
    expect(rows[0].archived_at).toBeInstanceOf(Date);
  });

  test.each([
    { durationMin: 5, priceCents: 0 },
    { durationMin: 480, priceCents: 100_000_000 },
  ])('accepts the limits %j', async (change) => {
    expect(await addService(await newOwner(), change)).toMatchObject(change);
  });

  test.each([
    { name: '' },
    { durationMin: 0 },
    { durationMin: 4 },
    { durationMin: 7 },
    { durationMin: 485 },
    { durationMin: 7.5 },
    { durationMin: '30' },
    { durationMin: undefined },
    { priceCents: -1 },
    { priceCents: 0.5 },
    { priceCents: 100_000_001 },
    { priceCents: '5' },
    { priceCents: undefined },
  ])('POST and PUT reject %j', async (change) => {
    const api = await newOwner();
    const { id } = await addService(api);
    expectError(await api('POST', '/business/services', { ...cleaning, ...change }), 400, 'INVALID_INPUT');
    expectError(await api('PUT', `/business/services/${id}`, { ...cleaning, ...change }), 400, 'INVALID_INPUT');
    expect((await api('GET', '/business/services')).body.services).toEqual([{ id, ...cleaning }]);
  });
});

describe('staff', () => {
  test('create, list by name, replace and archive', async () => {
    const api = await newOwner();
    const a = await addService(api, { name: 'A' });
    const b = await addService(api, { name: 'B' });
    const created = await api('POST', '/business/staff', { name: ' Dr. Sara ', serviceIds: [b.id, a.id.toUpperCase()] });
    expect(created.status).toBe(201);
    const sara = { id: expect.any(String), name: 'Dr. Sara', serviceIds: [a.id, b.id] };
    expect(created.body).toEqual({ staffMember: sara });
    const lee = await addStaff(api, [], 'dr. Lee');
    expect((await api('GET', '/business/staff')).body).toEqual({ staff: [lee, sara] });

    const { id } = created.body.staffMember;
    const updated = await api('PUT', `/business/staff/${id}`, { name: 'Dr. S', serviceIds: [b.id] });
    expect([updated.status, updated.body]).toEqual([200, { staffMember: { id, name: 'Dr. S', serviceIds: [b.id] } }]);
    const emptied = await api('PUT', `/business/staff/${id}`, { name: 'Dr. S', serviceIds: [] });
    expect(emptied.body.staffMember.serviceIds).toEqual([]);

    const removed = await api('DELETE', `/business/staff/${id}`);
    expect([removed.status, removed.body]).toEqual([204, undefined]);
    expect((await api('GET', '/business/staff')).body).toEqual({ staff: [lee] });
    expect((await pool.query('SELECT 1 FROM staff WHERE id = $1', [id])).rowCount).toBe(1);
  });

  test('an archived service disappears from serviceIds and cannot be chosen', async () => {
    const api = await newOwner();
    const [a, b] = [await addService(api, { name: 'A' }), await addService(api, { name: 'B' })];
    const sara = await addStaff(api, [a.id, b.id]);
    await api('DELETE', `/business/services/${a.id}`);
    expect((await api('GET', '/business/staff')).body.staff).toEqual([{ ...sara, serviceIds: [b.id] }]);
    const body = { name: 'Dr. Sara', serviceIds: [a.id] };
    expectError(await api('PUT', `/business/staff/${sara.id}`, body), 400, 'INVALID_INPUT');
  });

  test('bad input gives 400 and saves nothing, not even the name', async () => {
    const api = await newOwner();
    const other = await addService(await newOwner());
    const mine = await addService(api);
    const sara = await addStaff(api, [mine.id]);
    const bad: unknown[] = [
      { name: '', serviceIds: [] },
      { name: 'New' },
      { name: 'New', serviceIds: 'x' },
      { name: 'New', serviceIds: [1] },
      { name: 'New', serviceIds: ['nope'] },
      { name: 'New', serviceIds: [mine.id, mine.id] },
      { name: 'New', serviceIds: [mine.id, mine.id.toUpperCase()] },
      { name: 'New', serviceIds: [mine.id, other.id] },
      { name: 'New', serviceIds: [randomUUID()] },
      { name: 'New', serviceIds: Array.from({ length: 101 }, () => randomUUID()) },
    ];
    for (const body of bad) {
      expectError(await api('POST', '/business/staff', body), 400, 'INVALID_INPUT');
      expectError(await api('PUT', `/business/staff/${sara.id}`, body), 400, 'INVALID_INPUT');
    }
    expect((await api('GET', '/business/staff')).body).toEqual({ staff: [sara] });
  });

  test('accepts 100 services', async () => {
    const api = await newOwner();
    const { rows } = await pool.query(
      `INSERT INTO services (business_id, name, duration_min, price_cents)
       SELECT businesses.id, 'S' || n, 30, 0 FROM businesses, generate_series(1, 100) n RETURNING id`,
    );
    expect((await addStaff(api, rows.map((row) => row.id))).serviceIds).toHaveLength(100);
  });

  test('a service archived at the same moment is not assigned', async () => {
    const api = await newOwner();
    const service = await addService(api);
    const sara = await addStaff(api);
    const body = { name: 'Dr. Sara', serviceIds: [service.id] };
    const [archived, updated, created] = await inOrder(
      () => api('DELETE', `/business/services/${service.id}`),
      () => api('PUT', `/business/staff/${sara.id}`, body),
      () => api('POST', '/business/staff', body),
    );
    expect(archived!.status).toBe(204);
    expectError(updated!, 400, 'INVALID_INPUT');
    expectError(created!, 400, 'INVALID_INPUT');
    expect((await pool.query('SELECT 1 FROM staff_services')).rowCount).toBe(0);
  });

  test('archiving waits for a staff change that is under way', async () => {
    const api = await newOwner();
    const service = await addService(api);
    const [created, archived] = await inOrder(
      () => api('POST', '/business/staff', { name: 'Dr. Sara', serviceIds: [service.id] }),
      () => api('DELETE', `/business/services/${service.id}`),
    );
    expect([created!.status, archived!.status]).toEqual([201, 204]);
    expect((await api('GET', '/business/staff')).body.staff[0].serviceIds).toEqual([]);
  });

  test('replacements of services at once do not mix', async () => {
    const api = await newOwner();
    const ids: string[] = [];
    for (let i = 0; i < 6; i++) ids.push((await addService(api, { name: `S${i}` })).id);
    const sara = await addStaff(api);
    const halves = [ids.slice(0, 3), ids.slice(3)];
    for (let round = 0; round < 5; round++) {
      const results = await Promise.all(
        [0, 1, 0, 1].map((h) => api('PUT', `/business/staff/${sara.id}`, { name: `N${h}`, serviceIds: halves[h] })),
      );
      expect(results.map((r) => r.status)).toEqual([200, 200, 200, 200]);
      const saved = (await api('GET', '/business/staff')).body.staff[0];
      expect(saved.serviceIds).toEqual(halves[Number(saved.name.slice(1))]);
    }
  });
});

describe('working hours', () => {
  async function setup() {
    const api = await newOwner();
    const { id } = await addStaff(api);
    const path = `/business/staff/${id}/working-hours`;
    return {
      put: (workingHours: unknown) => api('PUT', path, { workingHours }),
      putBody: (body: unknown) => api('PUT', path, body),
      get: async () => (await api('GET', path)).body,
    };
  }
  const period = (weekday: unknown, startTime: unknown, endTime: unknown) => ({ weekday, startTime, endTime });

  test('start empty, are replaced as a whole, sorted, and can be cleared', async () => {
    const { put, get } = await setup();
    expect(await get()).toEqual({ workingHours: [] });
    const res = await put([period(6, '00:00', '23:59'), period(0, '13:00', '17:30'), period(0, '09:00', '13:00')]);
    const sorted = [period(0, '09:00', '13:00'), period(0, '13:00', '17:30'), period(6, '00:00', '23:59')];
    expect([res.status, res.body]).toEqual([200, { workingHours: sorted }]);
    expect(await get()).toEqual({ workingHours: sorted });
    await put(week);
    expect(await get()).toEqual({ workingHours: week });
    expect((await put([])).body).toEqual({ workingHours: [] });
    expect(await get()).toEqual({ workingHours: [] });
  });

  const day = (count: number, weekday = 2) =>
    Array.from({ length: count }, (_, i) => period(weekday, `1${i}:00`, `1${i}:30`));

  test('accept 6 periods on every day', async () => {
    const { put } = await setup();
    const full = [0, 1, 2, 3, 4, 5, 6].flatMap((weekday) => day(6, weekday));
    expect((await put(full)).body).toEqual({ workingHours: full });
  });

  test.each([
    ['7 periods in a day', day(7)],
    ['overlap', [period(1, '09:00', '12:00'), period(1, '11:59', '13:00')]],
    ['one inside another, sent out of order', [period(1, '10:00', '11:00'), period(1, '09:00', '12:00')]],
    ['the same period twice', [...week, ...week]],
    ['end equal to start', [period(1, '09:00', '09:00')]],
    ['a night shift', [period(1, '22:00', '06:00')]],
    ['24:00', [period(1, '09:00', '24:00')]],
    ['seconds', [period(1, '09:00:00', '10:00')]],
    ['a one-digit hour', [period(1, '9:00', '10:00')]],
    ['minute 60', [period(1, '09:60', '10:00')]],
    ['a trailing newline', [period(1, '09:00\n', '10:00')]],
    ['weekday 7', [period(7, '09:00', '10:00')]],
    ['weekday -1', [period(-1, '09:00', '10:00')]],
    ['weekday 1.5', [period(1.5, '09:00', '10:00')]],
    ['weekday as text', [period('1', '09:00', '10:00')]],
    ['a missing time', [period(1, '09:00', undefined)]],
    ['null in the list', [null]],
    ['not a list', 'x'],
    ['nothing', undefined],
  ])('reject %s and keep the old hours', async (_name, workingHours) => {
    const { put, get } = await setup();
    await put(week);
    expectError(await put(workingHours), 400, 'INVALID_INPUT');
    expect(await get()).toEqual({ workingHours: week });
  });

  test('replacements at once do not mix', async () => {
    const { put, get } = await setup();
    const weeks = [1, 2].map((n) => [0, 1, 2, 3, 4, 5, 6].map((d) => period(d, `0${n}:00`, `1${n}:00`)));
    for (let round = 0; round < 5; round++) {
      await put([]);
      const results = await Promise.all([0, 1, 0, 1].map((w) => put(weeks[w])));
      results.forEach((res, i) => expect([res.status, res.body.workingHours]).toEqual([200, weeks[i % 2]]));
      expect(weeks).toContainEqual((await get()).workingHours);
    }
  });
});

describe('time off', () => {
  /** Starts an app whose clock is fixed, with one staff member in the given timezone. */
  async function setup(now = '2027-01-12T10:00:00Z', timezone = 'Asia/Karachi') {
    const root = await startApp({ now: () => new Date(now) });
    const api = await newOwner({ ...dental, timezone });
    const { id } = await addStaff(api);
    const path = `/business/staff/${id}/time-off`;
    return {
      add: (startDate: unknown, endDate: unknown) => api('POST', path, { startDate, endDate }, root),
      list: async () =>
        (await api('GET', path, undefined, root)).body.timeOff.map((o: any) => `${o.startDate}/${o.endDate}`),
      remove: (offId: string) => api('DELETE', `${path}/${offId}`, undefined, root),
    };
  }

  test('add, list by start date, allow overlaps, and delete', async () => {
    const { add, list, remove } = await setup();
    const res = await add('2027-03-01', '2027-03-05');
    expect(res.status).toBe(201);
    expect(res.body).toEqual({ daysOff: { id: expect.any(String), startDate: '2027-03-01', endDate: '2027-03-05' } });
    await add('2027-02-01', '2027-03-02');
    expect(await list()).toEqual(['2027-02-01/2027-03-02', '2027-03-01/2027-03-05']);
    const removed = await remove(res.body.daysOff.id);
    expect([removed.status, removed.body]).toEqual([204, undefined]);
    expect(await list()).toEqual(['2027-02-01/2027-03-02']);
    expectError(await remove(res.body.daysOff.id), 404, 'NOT_FOUND');
  });

  // 20:00 UTC on the 12th is already the 13th in Karachi (+5) and still the 12th in New York (-5).
  // 03:00 UTC on the 12th is still the 11th in New York.
  test.each([
    ['2027-01-12T20:00:00Z', 'Asia/Karachi', '2027-01-12', '2027-01-13'],
    ['2027-01-12T18:59:59Z', 'Asia/Karachi', '2027-01-11', '2027-01-12'],
    ['2027-01-12T20:00:00Z', 'America/New_York', '2027-01-11', '2027-01-12'],
    ['2027-01-12T03:00:00Z', 'America/New_York', '2027-01-10', '2027-01-11'],
  ])('at %s in %s, %s is over and %s is today', async (now, timezone, yesterday, today) => {
    const { add, list } = await setup(now, timezone);
    expectError(await add('2027-01-01', yesterday), 400, 'INVALID_INPUT');
    expect((await add('2027-01-01', today)).status).toBe(201);
    await pool.query("INSERT INTO time_off (staff_id, start_date, end_date) SELECT id, '2027-01-01', $1 FROM staff", [
      yesterday,
    ]);
    expect(await list()).toEqual([`2027-01-01/${today}`]);
  });

  test('accepts one day, a leap day and exactly 366 days', async () => {
    const { add, list } = await setup();
    expect((await add('2027-01-12', '2027-01-12')).status).toBe(201);
    expect((await add('2028-02-29', '2028-02-29')).status).toBe(201);
    expect((await add('2029-01-01', '2030-01-01')).status).toBe(201);
    expect(await list()).toEqual(['2027-01-12/2027-01-12', '2028-02-29/2028-02-29', '2029-01-01/2030-01-01']);
  });

  test.each([
    ['367 days', '2029-01-01', '2030-01-02'],
    ['end before start', '2027-03-02', '2027-03-01'],
    ['30 February', '2027-02-01', '2027-02-30'],
    ['29 February in a normal year', '2027-02-29', '2027-03-01'],
    ['month 13', '2027-13-01', '2027-13-02'],
    ['year 0', '0000-01-01', '0000-01-02'],
    ['a time', '2027-03-01T00:00:00Z', '2027-03-02'],
    ['another format', '01/03/2027', '02/03/2027'],
    ['a number', 20270301, '2027-03-02'],
    ['no end', '2027-03-01', undefined],
  ])('rejects %s', async (_name, start, end) => {
    const { add, list } = await setup();
    expectError(await add(start, end), 400, 'INVALID_INPUT');
    expect(await list()).toEqual([]);
  });
});
