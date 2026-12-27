import { randomUUID } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import {
  addService,
  addStaff,
  book as bookAt,
  call,
  dental,
  everyDay,
  expectError,
  expectFields,
  inOrder,
  newPractice,
  newUser,
  pool,
  setHours,
  startApp,
  startDefaultApp,
  stopApps,
  UTC,
  waitingForLock,
  whileLocked,
  type Api,
  type Practice,
} from './testApp.js';

/** A time in January 2027; the 10th is a Sunday. */
const at = (text: string) => `2027-01-${text}:00Z`;

/** The app under test, whose clock shows `clock`. */
let root: string;
let clock: string;
let practice: Practice;
let customer: Api;
let other: Api;

/** The same user, but calling the app with the test clock. */
const withClock = (api: Api): Api => (method, path, body) => api(method, path, body, root);
const newCustomer = async () => withClock(await newUser('customer'));
async function newDentist(...options: Parameters<typeof newPractice>): Promise<Practice> {
  const made = await newPractice(...options);
  return { ...made, owner: withClock(made.owner) };
}
async function addColleague(to: Practice, name: string, periods = ['09:00-12:00']) {
  const { id } = await addStaff(to.owner, [to.service.id], name);
  await setHours(to.owner, id, everyDay(...periods));
  return id as string;
}

const book = (startsAt: string, change = {}, api = customer, where = practice) => bookAt(api, where, startsAt, change, root);
const booked = async (...args: Parameters<typeof book>) => {
  const res = await book(...args);
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return res.body.appointment;
};
const move = (id: string, startsAt: string, staffId: string | null = null, api = customer) =>
  api('PUT', `/appointments/${id}`, { staffId, startsAt });
const cancel = (id: string, api = customer) => api('POST', `/appointments/${id}/cancel`);
const show = async (id: string, api = customer) => (await api('GET', `/appointments/${id}`)).body.appointment;
const setStatus = (id: string, status: string) => pool.query('UPDATE appointments SET status = $2 WHERE id = $1', [id, status]);

const timesOf = (res: { body: any }) => res.body.days.flatMap((day: any) => day.slots.map((slot: any) => slot.startTime));
const slots = async (query = 'from=2027-01-12&days=1', where = practice) =>
  timesOf(await customer('GET', `/practices/${where.id}/slots?serviceId=${where.service.id}&${query}`));
const count = async () => (await pool.query('SELECT 1 FROM appointments')).rowCount;

/** Appointments added directly: one hour each, on different days from the 1st of this month on. */
const addMany = (number: number, month: string, status = 'booked') =>
  pool.query(
    `INSERT INTO appointments (customer_id, staff_id, service_id, starts_at, ends_at, status, price_cents, currency)
     SELECT users.id, $1, $2, day, day + interval '1 hour', $3, 1, 'PKR'
     FROM users, generate_series($4::timestamptz, $4::timestamptz + ($5 - 1) * interval '1 day', interval '1 day') AS day
     WHERE users.id = $6`,
    [practice.sara.id, practice.service.id, status, `${month}-01T20:00:00Z`, number, customerId],
  );
let customerId: string;

beforeAll(async () => {
  await startDefaultApp(); // Practices are set up with the real clock.
  root = await startApp({ now: () => new Date(clock) });
});
beforeEach(async () => {
  clock = at('10T00:00');
  await pool.query('TRUNCATE users CASCADE');
  practice = await newDentist({ timezone: UTC });
  [customer, other] = [await newCustomer(), await newCustomer()];
  customerId = (await customer('GET', '/me')).body.user.id;
});
afterAll(stopApps);

describe('access', () => {
  const X = randomUUID();
  const PATHS = [
    ['GET', '/appointments'],
    ['POST', '/appointments'],
    ['GET', `/appointments/${X}`],
    ['PUT', `/appointments/${X}`],
    ['GET', `/appointments/${X}/slots`],
    ['POST', `/appointments/${X}/cancel`],
  ] as const;

  test.each(PATHS)('%s %s needs a customer', async (method, path) => {
    expectError(await call(method, `/api${path}`, undefined, {}, root), 401, 'LOGIN_REQUIRED');
    expectError(await practice.owner(method, path), 403, 'CUSTOMERS_ONLY');
  });

  test("another customer's appointment gives 404 everywhere, like one that does not exist", async () => {
    const mine = await booked(at('12T09:00'));
    for (const id of [mine.id, X, 'nope', '%00']) {
      for (const [method, end, body] of [
        ['GET', ''],
        ['GET', '/slots'],
        ['PUT', '', { staffId: null, startsAt: at('13T09:00') }],
        ['PUT', '', { staffId: null, startsAt: mine.startsAt }],
        ['POST', '/cancel'],
      ] as const) {
        expectError(await other(method, `/appointments/${id}${end}`, body), 404, 'APPOINTMENT_NOT_FOUND');
      }
    }
    expect((await other('GET', '/appointments')).body).toEqual({ upcoming: [], past: [], hasMorePast: false });
    expect(await show(mine.id)).toEqual(mine);
  });

  test("another customer's requestId means nothing", async () => {
    const requestId = randomUUID();
    const mine = await booked(at('12T09:00'), { requestId });
    const theirs = await booked(at('12T10:00'), { requestId }, other);
    expect(theirs.id).not.toBe(mine.id);
  });
});

describe('book', () => {
  test('the example in spec.md, with a real booking', async () => {
    const karachi = await newDentist({ timezone: 'Asia/Karachi' });
    const short = await addService(karachi.owner, { name: 'Short' });
    await karachi.owner('PUT', `/business/staff/${karachi.sara.id}`, {
      name: 'Dr. Sara',
      serviceIds: [karachi.service.id, short.id],
    });
    expect(await slots(undefined, karachi)).toHaveLength(9);
    await booked(at('12T05:00'), { serviceId: short.id, durationMin: 30 }, customer, karachi);
    expect(await slots(undefined, karachi)).toEqual(['09:00', '10:30', '10:45', '11:00']);

    const requestId = randomUUID();
    const appointment = await booked(at('12T04:00'), { requestId }, customer, karachi);
    expect(appointment).toEqual({
      id: expect.stringMatching(/^[0-9a-f-]{36}$/),
      status: 'booked',
      startsAt: at('12T04:00'),
      endsAt: at('12T05:00'),
      date: '2027-01-12',
      startTime: '09:00',
      durationMin: 60,
      priceCents: 5000,
      currency: 'PKR',
      changeUntil: at('11T04:00'),
      changeUntilDate: '2027-01-11',
      changeUntilTime: '09:00',
      canChange: true,
      practice: { id: karachi.id, name: dental.name, address: dental.address, timezone: 'Asia/Karachi' },
      service: { id: karachi.service.id, name: 'Check-up' },
      staff: { id: karachi.sara.id, name: 'Dr. Sara' },
    });
    expect(await show(appointment.id)).toEqual(appointment);
    expect(await slots(undefined, karachi)).toEqual(['10:30', '10:45', '11:00']);
  });

  test('every free slot can be booked, and nothing else', async () => {
    await practice.owner('POST', `/business/staff/${practice.sara.id}/time-off`, { startDate: '2027-01-13', endDate: '2027-01-13' });
    await booked(at('12T10:00'));
    clock = at('12T09:00');
    for (const [why, startsAt] of [
      ['now', at('12T09:00')],
      ['the past', at('11T09:00')],
      ['long ago', '0000-01-01T00:00:00Z'],
      ['overlaps the next one', at('12T09:15')],
      ['is taken', at('12T10:00')],
      ['off the grid', at('12T11:05')],
      ['a fraction of a second off', '2027-01-12T11:00:00.001Z'],
      ['before opening', at('14T08:45')],
      ['does not fit before closing', at('14T11:15')],
      ['a day off', at('13T09:00')],
      ['more than 90 days ahead', '2027-04-13T09:00:00Z'],
      ['far away', '9999-12-31T23:59:59Z'],
    ] as const) {
      expectError(await book(startsAt), 409, 'SLOT_TAKEN');
      expect(await count(), why).toBe(1);
    }
    expect(await slots()).toEqual(['11:00']);
    await booked('2027-01-12T11:00:00.000Z'); // Milliseconds are fine.
    await booked('2027-04-12T09:00:00Z'); // The last day.
  });

  test('something that is not on the practice page gives 404', async () => {
    const elsewhere = await newDentist();
    const lazy = await addStaff(practice.owner, [], 'Offers nothing');
    for (const [change, code] of [
      [{ practiceId: randomUUID() }, 'PRACTICE_NOT_FOUND'],
      [{ serviceId: elsewhere.service.id }, 'SERVICE_NOT_FOUND'],
      [{ staffId: elsewhere.sara.id }, 'STAFF_NOT_FOUND'],
      [{ staffId: lazy.id }, 'STAFF_NOT_FOUND'],
    ] as const) {
      expectError(await book(at('12T09:00'), change), 404, code);
    }
    await setHours(practice.owner, practice.sara.id, []);
    expectError(await book(at('12T09:00')), 404, 'PRACTICE_NOT_FOUND');
  });

  test('bad values give 400 and name every wrong field', async () => {
    expectFields(
      await customer('POST', '/appointments', {}),
      'requestId', 'practiceId', 'serviceId', 'staffId', 'startsAt', 'priceCents', 'currency', 'durationMin',
    );
    for (const startsAt of ['', 'soon', '2027-01-12', '2027-01-12T09:00:00', '2027-01-12T09:00:00+05:00', '2027-02-30T09:00:00Z', 1799744400000, null]) {
      expectFields(await book(startsAt as string), 'startsAt');
    }
    for (const id of ['', 'nope', 5]) {
      expectFields(await book(at('12T09:00'), { requestId: id, staffId: id }), 'requestId', 'staffId');
    }
    expectFields(await book(at('12T09:00'), { requestId: null, staffId: undefined }), 'requestId', 'staffId');
    expectFields(await book(at('12T09:00'), { priceCents: '5000', currency: 'XXX', durationMin: 61 }), 'priceCents', 'currency', 'durationMin');
    expect(await count()).toBe(0);
  });

  test('checks in the order of the API doc', async () => {
    const requestId = randomUUID();
    const first = await booked(at('12T09:00'), { requestId });
    await addMany(9, '2027-02');
    const wrong = { startsAt: at('12T09:00'), priceCents: 1, serviceId: randomUUID() };
    // Each step repairs the first problem that is left.
    const again = await book(wrong.startsAt, { ...wrong, requestId, practiceId: randomUUID() });
    expect([again.status, again.body.appointment]).toEqual([200, first]);
    expectError(await book(wrong.startsAt, { ...wrong, practiceId: randomUUID() }), 404, 'PRACTICE_NOT_FOUND');
    expectError(await book(wrong.startsAt, wrong), 404, 'SERVICE_NOT_FOUND');
    expectError(await book(wrong.startsAt, { priceCents: 1 }), 409, 'SERVICE_CHANGED');
    expectError(await book(wrong.startsAt), 409, 'LIMIT_REACHED');
    await pool.query("DELETE FROM appointments WHERE starts_at > '2027-02-01'");
    expectError(await book(wrong.startsAt), 409, 'SLOT_TAKEN');
  });

  test('another price, currency or length gives SERVICE_CHANGED', async () => {
    expectError(await book(at('12T09:00'), { priceCents: 4999 }), 409, 'SERVICE_CHANGED');
    expectError(await book(at('12T09:00'), { durationMin: 30 }), 409, 'SERVICE_CHANGED');
    expectError(await book(at('12T09:00'), { currency: 'USD' }), 409, 'SERVICE_CHANGED');
    expect(await count()).toBe(0);
  });

  test('price, currency and length stay as booked; names and address are the current ones', async () => {
    const old = await booked(at('12T09:00'));
    await practice.owner('PUT', `/business/services/${practice.service.id}`, { name: 'New', durationMin: 90, priceCents: 1 });
    await practice.owner('PUT', '/business', { name: 'Moved', address: 'New St', timezone: 'Asia/Karachi', currency: 'USD' });
    await practice.owner('PUT', `/business/staff/${practice.sara.id}`, { name: 'Prof. Sara', serviceIds: [practice.service.id] });
    expect(await show(old.id)).toEqual({
      ...old,
      startTime: '14:00',
      changeUntilTime: '14:00',
      practice: { id: practice.id, name: 'Moved', address: 'New St', timezone: 'Asia/Karachi' },
      service: { ...old.service, name: 'New' },
      staff: { ...old.staff, name: 'Prof. Sara' },
    });
    const moved = (await move(old.id, at('13T04:00'))).body.appointment; // 09:00 there now.
    expect(moved).toMatchObject({ endsAt: at('13T05:00'), durationMin: 60, priceCents: 5000, currency: 'PKR' });
  });

  test('anyone: the fewest appointments that day, not counting cancelled ones, then the first name', async () => {
    const adam = await addColleague(practice, 'dr. Adam');
    const sara = practice.sara.id;
    const pick = async (startsAt: string) => (await booked(startsAt, { staffId: null })).staff.id;
    // Other days do not count.
    await booked(at('11T09:00'), { staffId: adam });
    expect(await pick(at('12T09:00'))).toBe(adam); // A tie.
    expect(await pick(at('12T10:00'))).toBe(sara);
    expect(await pick(at('12T11:00'))).toBe(adam);
    expect(await pick(at('12T11:00'))).toBe(sara); // Only she is free.
    expectError(await book(at('12T11:00'), { staffId: null }), 409, 'SLOT_TAKEN');
    // Two each. Without one of Dr. Sara's, she has fewer.
    const { upcoming } = (await customer('GET', '/appointments')).body;
    await cancel(upcoming.find((a: any) => a.startsAt === at('12T10:00')).id);
    expect(await pick(at('12T10:00'))).toBe(sara);
  });

  test('"that day" is the day at the practice', async () => {
    // 10 hours ahead of UTC: 09:00 on the 13th there is 23:00 on the 12th in UTC.
    const far = await newDentist({ timezone: 'Australia/Brisbane' }, ['09:00-12:00']);
    const adam = await addColleague(far, 'Adam', ['09:00-12:00']);
    await booked(at('12T01:00'), { staffId: adam }, customer, far); // 11:00 on the 12th.
    expect((await booked(at('12T23:00'), { staffId: null }, customer, far)).staff.id).toBe(adam);
    expect((await booked(at('13T01:00'), { staffId: null }, customer, far)).staff.id).toBe(far.sara.id);
  });

  test('the same requestId never books twice, and shows the appointment as it is now', async () => {
    const requestId = randomUUID();
    const first = await booked(at('12T09:00'), { requestId });
    await cancel(first.id);
    const again = await book(at('12T09:00'), { requestId: requestId.toUpperCase() });
    expect([again.status, again.body.appointment]).toEqual([200, { ...first, status: 'cancelled', canChange: false }]);
    expect(await count()).toBe(1);
    // One that failed was never used.
    const failed = randomUUID();
    expectError(await book(at('12T09:05'), { requestId: failed }), 409, 'SLOT_TAKEN');
    await booked(at('12T09:00'), { requestId: failed });
  });

  test('at most 10 upcoming; ended, cancelled and closed ones do not count, and may overlap', async () => {
    await addMany(20, '2026-11');
    await addMany(20, '2027-03', 'cancelled');
    await addMany(5, '2027-05', 'completed');
    await addMany(8, '2027-02');
    const adam = await addColleague(practice, 'Adam');
    const ninth = await booked(at('12T09:00'));
    await booked(at('12T09:00'), { staffId: adam });
    const res = await book(at('12T10:00'));
    expectError(res, 409, 'LIMIT_REACHED');
    expect(res.body.error.message).toContain('10');
    expect((await move(ninth.id, at('12T10:00'))).status).toBe(200); // Moving is not a new booking.
    await booked(at('12T11:00'), {}, other);
    // One that is going on still counts, until it ends.
    clock = at('12T09:59');
    expectError(await book(at('13T09:00')), 409, 'LIMIT_REACHED');
    clock = at('12T10:00');
    await booked(at('13T09:00'));
  });
});

describe('list', () => {
  test('upcoming soonest first, past latest first', async () => {
    const add = async (day: string, status = 'booked') => {
      const { id } = await booked(at(`${day}T09:00`));
      await setStatus(id, status);
      return id;
    };
    const [d13, d11, d14, d12, d15, d16] = [
      await add('13'), await add('11'), await add('14', 'cancelled'), await add('12'), await add('15', 'completed'), await add('16', 'no_show'),
    ];
    const ids = async () => {
      const { upcoming, past, hasMorePast } = (await customer('GET', '/appointments')).body;
      expect(hasMorePast).toBe(false);
      return [upcoming.map((a: any) => a.id), past.map((a: any) => a.id)];
    };
    expect(await ids()).toEqual([[d11, d12, d13], [d16, d15, d14]]);
    clock = at('11T09:59'); // Still going on.
    expect(await ids()).toEqual([[d11, d12, d13], [d16, d15, d14]]);
    clock = at('11T10:00');
    expect(await ids()).toEqual([[d12, d13], [d16, d15, d14, d11]]);
    const [first] = (await customer('GET', '/appointments')).body.upcoming;
    expect(first).toEqual(await show(first.id));
  });

  test('at most 50 past ones, and says when there are more', async () => {
    await addMany(50, '2026-10');
    const list = async () => (await customer('GET', '/appointments')).body;
    let res = await list();
    expect([res.past.length, res.hasMorePast]).toEqual([50, false]);
    await addMany(1, '2026-12');
    res = await list();
    expect([res.past.length, res.hasMorePast, res.past[0].date, res.past[49].date]).toEqual([50, true, '2026-12-01', '2026-10-02']);
  });
});

describe('reschedule', () => {
  test('by 15 minutes over itself, keeping everything else', async () => {
    const old = await booked(at('12T09:00'));
    const res = await customer('GET', `/appointments/${old.id}/slots?from=2027-01-12&days=1`);
    expect(timesOf(res)).toEqual(['09:00', '09:15', '09:30', '09:45', '10:00', '10:15', '10:30', '10:45', '11:00']);
    expect(await slots()).toEqual(['10:00', '10:15', '10:30', '10:45', '11:00']);
    const moved = await move(old.id, at('12T09:15'), practice.sara.id);
    expect(moved.status).toBe(200);
    expect(moved.body.appointment).toEqual({
      ...old, startsAt: at('12T09:15'), endsAt: at('12T10:15'), startTime: '09:15', changeUntil: at('11T09:15'), changeUntilTime: '09:15',
    });
    expect(await show(old.id)).toEqual(moved.body.appointment);
  });

  test('its slots look like those of the practice, with the saved length', async () => {
    const { id } = await booked(at('20T09:00'));
    await practice.owner('PUT', `/business/services/${practice.service.id}`, { name: 'S', durationMin: 120, priceCents: 1 });
    const own = await customer('GET', `/appointments/${id}/slots`);
    expect(own.body).toMatchObject({ today: '2027-01-10', lastDate: '2027-04-10' });
    expect(own.body.days.map((day: any) => [day.date, day.slots.length])).toEqual(
      ['10', '11', '12', '13', '14', '15', '16'].map((day) => [`2027-01-${day}`, 9]),
    );
    expect(await slots('days=1')).toHaveLength(5);
    expectFields(await customer('GET', `/appointments/${id}/slots?staffId=x&from=x&days=0`), 'staffId', 'from', 'days');
    expectFields(await customer('PUT', `/appointments/${id}`, {}), 'staffId', 'startsAt');
  });

  test('anyone keeps the same person if free, or else takes another', async () => {
    const adam = await addColleague(practice, 'Adam');
    const { id } = await booked(at('12T09:00'));
    await booked(at('12T11:00'), {}, other);
    // Dr. Adam has fewer appointments, but Dr. Sara is free.
    expect((await move(id, at('12T10:00'))).body.appointment.staff.id).toBe(practice.sara.id);
    expect((await move(id, at('12T10:15'))).body.appointment.staff.id).toBe(adam);
    expect((await move(id, at('12T10:15'), practice.sara.id)).status).toBe(409);
    expect((await move(id, at('12T09:00'), practice.sara.id)).body.appointment.staff.id).toBe(practice.sara.id);
  });

  test('someone who does not offer the service gives 404', async () => {
    const { id } = await booked(at('12T09:00'));
    const adam = await addColleague(practice, 'Adam');
    const getSlots = (staffId?: string) => customer('GET', `/appointments/${id}/slots${staffId ? `?staffId=${staffId}` : ''}`);
    const stopOffering = (staffId: string) => practice.owner('PUT', `/business/staff/${staffId}`, { name: 'S', serviceIds: [] });
    for (const staffId of [randomUUID(), (await newDentist()).sara.id]) {
      expectError(await move(id, at('13T09:00'), staffId), 404, 'STAFF_NOT_FOUND');
      expectError(await getSlots(staffId), 404, 'STAFF_NOT_FOUND');
    }
    await stopOffering(practice.sara.id);
    expectError(await move(id, at('13T09:00'), practice.sara.id), 404, 'STAFF_NOT_FOUND');
    expect(timesOf(await getSlots())).toHaveLength(63);
    await stopOffering(adam);
    for (const staffId of [undefined, practice.sara.id]) {
      expectError(await move(id, at('13T09:00'), staffId), 404, 'SERVICE_NOT_FOUND');
      expectError(await getSlots(staffId), 404, 'SERVICE_NOT_FOUND');
    }
    expect((await move(id, at('12T09:00'))).status).toBe(200); // Already there, so nothing to do.
    expect((await cancel(id)).status).toBe(200);
  });

  test('to a time that is not free leaves the old time', async () => {
    const mine = await booked(at('12T09:00'));
    await booked(at('12T10:15'), {}, other);
    for (const startsAt of [at('12T09:30'), at('12T10:15'), at('12T09:20'), at('09T09:00'), '2027-04-11T09:00:00Z']) {
      expectError(await move(mine.id, startsAt), 409, 'SLOT_TAKEN');
    }
    expect(await show(mine.id)).toEqual(mine);
  });
});

describe('cancel', () => {
  test('frees the time at once, and twice is fine, also later', async () => {
    const mine = await booked(at('12T09:00'));
    const res = await cancel(mine.id);
    expect([res.status, res.body.appointment]).toEqual([200, { ...mine, status: 'cancelled', canChange: false }]);
    await booked(at('12T09:00'), {}, other);
    clock = at('12T08:00');
    expect((await cancel(mine.id)).body).toEqual(res.body);
  });
});

describe('what cannot be changed', () => {
  const attempts = (id: string) => [
    () => customer('GET', `/appointments/${id}/slots`),
    () => move(id, at('14T09:00')),
    () => cancel(id),
  ];

  test('exactly 24 hours before is in time, one moment less is too late', async () => {
    const mine = await booked(at('12T09:00'));
    clock = at('11T09:00');
    expect(await show(mine.id)).toMatchObject({ canChange: true, changeUntil: at('11T09:00') });
    expect((await customer('GET', `/appointments/${mine.id}/slots`)).status).toBe(200);
    for (const late of ['2027-01-11T09:00:00.001Z', '2027-01-11T09:00:01Z', at('12T09:30'), at('13T09:00')]) {
      clock = late;
      expect((await show(mine.id)).canChange).toBe(false);
      for (const attempt of attempts(mine.id)) expectError(await attempt(), 409, 'TOO_LATE');
    }
    expect((await move(mine.id, mine.startsAt)).status).toBe(200); // Changes nothing.
    clock = at('11T09:00');
    expect((await move(mine.id, at('12T10:00'))).status).toBe(200);
    clock = at('11T10:00');
    expect((await cancel(mine.id)).status).toBe(200);
  });

  test('booking less than 24 hours ahead is allowed, and then fixed', async () => {
    clock = at('12T08:59');
    const mine = await booked(at('12T09:00'));
    expect(mine.canChange).toBe(false);
    expectError(await cancel(mine.id), 409, 'TOO_LATE');
  });

  test('24 hours are real hours when the clocks change', async () => {
    const london = await newDentist({ timezone: 'Europe/London' });
    clock = '2027-03-20T00:00:00Z';
    // Clocks go forward in the night before the 28th: 09:00 is 08:00 in UTC.
    const mine = await booked('2027-03-28T08:00:00Z', {}, customer, london);
    expect(mine).toMatchObject({ startTime: '09:00', endsAt: '2027-03-28T09:00:00Z', changeUntil: '2027-03-27T08:00:00Z', changeUntilDate: '2027-03-27', changeUntilTime: '08:00' });
    // Back in New York: 01:30 happens twice, and both can be booked.
    clock = '2027-11-01T00:00:00Z';
    const newYork = await newDentist({ timezone: 'America/New_York' }, ['00:30-02:30']);
    for (const startsAt of ['2027-11-07T05:30:00Z', '2027-11-07T06:30:00Z']) {
      const twice = await booked(startsAt, {}, customer, newYork);
      expect(twice).toMatchObject({ date: '2027-11-07', startTime: '01:30', durationMin: 60 });
    }
  });

  test.each(['cancelled', 'completed', 'no_show'])('one that is %s gives APPOINTMENT_CLOSED, before TOO_LATE', async (status) => {
    const mine = await booked(at('12T09:00'));
    await setStatus(mine.id, status);
    for (clock of [at('10T00:00'), at('12T00:00')]) {
      const [getSlots, moveIt, cancelIt] = attempts(mine.id);
      expectError(await getSlots!(), 409, 'APPOINTMENT_CLOSED');
      expectError(await moveIt!(), 409, 'APPOINTMENT_CLOSED');
      expectError(await move(mine.id, mine.startsAt), 409, 'APPOINTMENT_CLOSED');
      if (status === 'cancelled') expect((await cancelIt!()).status).toBe(200);
      else expectError(await cancelIt!(), 409, 'APPOINTMENT_CLOSED');
    }
  });
});

describe('at the same moment', () => {
  const codes = (results: Awaited<ReturnType<typeof call>>[]) =>
    results.map((res) => res.body?.error?.code ?? res.status).sort();

  test.each([['a named person', () => practice.sara.id], ['anyone', () => null]])(
    'two customers, one slot, with %s: one gets it, 36 times',
    async (_name, staffId) => {
      const people = await Promise.all(Array.from({ length: 8 }, newCustomer));
      // 36 different slots; every customer tries at most 9 of them.
      const days = Array.from({ length: 12 }, (_, i) => String(i + 11));
      const times = days.flatMap((day) => ['09:00', '10:00', '11:00'].map((time) => at(`${day}T${time}`)));
      const results = await Promise.all(
        times.map((startsAt, i) =>
          Promise.all([0, 4].map((half) => book(startsAt, { staffId: staffId() }, people[half + (i % 4)]!))),
        ),
      );
      for (const pair of results) expect(codes(pair)).toEqual([201, 'SLOT_TAKEN']);
      expect(await count()).toBe(36);
    },
  );

  test('three customers, one slot, two people free: both get someone else', async () => {
    await addColleague(practice, 'Adam');
    const third = await newCustomer();
    const results = await Promise.all([customer, other, third].map((api) => book(at('12T09:00'), { staffId: null }, api)));
    expect(codes(results)).toEqual([201, 201, 'SLOT_TAKEN']);
    const { rows } = await pool.query('SELECT DISTINCT staff_id FROM appointments');
    expect(rows).toHaveLength(2);
  });

  test('the same requestId: booked once, and every answer shows it', async () => {
    for (const day of ['12', '13', '14', '15', '16']) {
      const requestId = randomUUID();
      const results = await Promise.all(Array.from({ length: 4 }, () => book(at(`${day}T09:00`), { requestId })));
      expect(codes(results)).toEqual([200, 200, 200, 201]);
      expect(new Set(results.map((res) => res.body.appointment.id)).size).toBe(1);
    }
    expect(await count()).toBe(5);
  });

  test('the limit of 10 holds across two practices', async () => {
    const second = await newDentist({ timezone: UTC });
    await addMany(9, '2027-02');
    const results = await inOrder(
      () => book(at('12T09:00')),
      () => book(at('12T09:00'), {}, customer, second),
    );
    expect(codes(results)).toEqual([201, 'LIMIT_REACHED']);
  });

  test('many bookings at two practices, in both orders, never wait for each other', async () => {
    const second = await newDentist({ timezone: UTC });
    const results = await Promise.all(
      ['11', '12', '13', '14', '15'].flatMap((day) => [
        book(at(`${day}T09:00`)),
        book(at(`${day}T10:00`), {}, customer, second),
        book(at(`${day}T09:00`), {}, other, second),
        book(at(`${day}T10:00`), {}, other),
      ]),
    );
    expect(new Set(codes(results))).toEqual(new Set([201]));
  });

  test('one customer who books, moves and cancels at once never waits in a circle', async () => {
    const mine = await Promise.all(['11', '12', '13'].map((day) => booked(at(`${day}T09:00`))));
    for (let round = 0; round < 5; round++) {
      const hour = round % 2 ? '10' : '11';
      const results = await Promise.all([
        ...mine.map((old, i) => move(old.id, at(`${15 + i}T${hour}:00`))),
        book(at(`${18 + round}T09:00`)),
        ...mine.map((old, i) => move(old.id, at(`${15 + i}T09:00`))),
        cancel((await booked(at('14T09:00'))).id),
      ]);
      expect(results.map((res) => res.status)).toEqual([200, 200, 200, 201, 200, 200, 200, 200]);
    }
  });

  test('moving to a slot that someone else is booking leaves the old time', async () => {
    const mine = await booked(at('12T09:00'));
    const [theirs, moved] = await inOrder(
      () => book(at('12T11:00'), {}, other),
      () => move(mine.id, at('12T11:00')),
    );
    expect(theirs!.status).toBe(201);
    expectError(moved!, 409, 'SLOT_TAKEN');
    expect(await show(mine.id)).toEqual(mine);
  });

  test('two customers who swap: nobody loses an appointment', async () => {
    const [mine, theirs] = [await booked(at('12T09:00')), await booked(at('12T10:00'), {}, other)];
    const results = await Promise.all([move(mine.id, theirs.startsAt), move(theirs.id, mine.startsAt, null, other)]);
    expect(codes(results)).toEqual(['SLOT_TAKEN', 'SLOT_TAKEN']);
    expect([await show(mine.id), await show(theirs.id, other)]).toEqual([mine, theirs]);
  });

  test('moving and cancelling the same one', async () => {
    const mine = await booked(at('12T09:00'));
    const [cancelled, moved] = await inOrder(() => cancel(mine.id), () => move(mine.id, at('13T09:00')));
    expect(cancelled!.status).toBe(200);
    expectError(moved!, 409, 'APPOINTMENT_CLOSED');
  });

  test('the time that counts is after the waiting', async () => {
    const mine = await booked(at('12T09:00'));
    clock = at('11T09:00');
    let results: ReturnType<typeof call>[] = [];
    await whileLocked('business', async () => {
      results = [cancel(mine.id), book(at('11T09:15'), {}, other)];
      await waitingForLock(2);
      clock = at('11T09:15');
    });
    expectError(await results[0]!, 409, 'TOO_LATE');
    expectError(await results[1]!, 409, 'SLOT_TAKEN');
  });

  test('the database has the last word when something skips the queue', async () => {
    const mine = await booked(at('12T09:00'));
    for (const attempt of [() => book(at('12T11:00')), () => move(mine.id, at('12T11:00'))]) {
      const sneaky = await pool.connect();
      await sneaky.query('BEGIN');
      await sneaky.query(
        `INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at, price_cents, currency)
         VALUES ('Guest', $1, $2, $3, $4, 0, 'PKR')`,
        [practice.sara.id, practice.service.id, at('12T11:00'), at('12T12:00')],
      );
      const result = attempt();
      await waitingForLock(1);
      await sneaky.query('COMMIT');
      sneaky.release();
      expectError(await result, 409, 'SLOT_TAKEN');
      await pool.query('DELETE FROM appointments WHERE guest_name IS NOT NULL');
    }
    expect(await show(mine.id)).toEqual(mine);
  });

  describe('as an owner change', () => {
    const staffPath = () => `/business/staff/${practice.sara.id}`;
    const servicePath = () => `/business/services/${practice.service.id}`;
    const days = { startDate: '2027-01-12', endDate: '2027-01-12' };
    const dearer = { name: 'Check-up', durationMin: 60, priceCents: 6000 };
    const nine = () => book(at('12T09:00'));

    test.each<[string, () => ReturnType<typeof call>, number, string]>([
      ['the service is removed', () => practice.owner('DELETE', servicePath()), 404, 'SERVICE_NOT_FOUND'],
      ['the staff member is removed', () => practice.owner('DELETE', staffPath()), 404, 'STAFF_NOT_FOUND'],
      ['the price changes', () => practice.owner('PUT', servicePath(), dearer), 409, 'SERVICE_CHANGED'],
      ['the currency changes', () => practice.owner('PUT', '/business', { ...dental, timezone: UTC, currency: 'USD' }), 409, 'SERVICE_CHANGED'],
      ['days off are added', () => practice.owner('POST', `${staffPath()}/time-off`, days), 409, 'SLOT_TAKEN'],
      ['hours change', () => practice.owner('PUT', `${staffPath()}/working-hours`, { workingHours: everyDay('13:00-17:00') }), 409, 'SLOT_TAKEN'],
      ['the service is taken from her', () => practice.owner('PUT', staffPath(), { name: 'S', serviceIds: [] }), 404, 'STAFF_NOT_FOUND'],
    ])('%s just before', async (_name, change, status, code) => {
      // Someone else and another service keep the practice open.
      const extra = await addService(practice.owner, { name: 'Extra' });
      const adam = await addStaff(practice.owner, [practice.service.id, extra.id], 'Adam');
      await setHours(practice.owner, adam.id, everyDay('09:00-12:00'));
      const [changed, res] = await inOrder(change, nine);
      expect(changed!.status).toBeLessThan(300);
      expectError(res!, status, code as Parameters<typeof expectError>[2]);
      expect(await count()).toBe(0);
    });

    test('a booking just before', async () => {
      const [first, service, staff, off, price] = await inOrder(
        nine,
        () => practice.owner('DELETE', servicePath()),
        () => practice.owner('DELETE', staffPath()),
        () => practice.owner('POST', `${staffPath()}/time-off`, days),
        () => practice.owner('PUT', servicePath(), dearer),
      );
      expect(first!.status).toBe(201);
      expectError(service!, 409, 'HAS_APPOINTMENTS');
      expectError(staff!, 409, 'HAS_APPOINTMENTS');
      expect([off!.status, off!.body.appointmentCount]).toEqual([201, 1]);
      expect(price!.status).toBe(200);
      expect(await show(first!.body.appointment.id)).toEqual(first!.body.appointment);
    });

    test('days off are removed just before', async () => {
      const { daysOff } = (await practice.owner('POST', `${staffPath()}/time-off`, days)).body;
      const [, res] = await inOrder(() => practice.owner('DELETE', `${staffPath()}/time-off/${daysOff.id}`), nine);
      expect(res!.status).toBe(201);
    });

    test('the timezone changes just before', async () => {
      const [changed, res] = await inOrder(() => practice.owner('PUT', '/business', dental), nine); // 14:00 in Karachi.
      expect(changed!.status).toBe(200);
      expectError(res!, 409, 'SLOT_TAKEN');
    });
  });
});

describe('for the owner', () => {
  test('staff and services with upcoming appointments cannot be removed, until those end or are cancelled', async () => {
    const extra = await addService(practice.owner, { name: 'Never booked' });
    const mine = await booked(at('12T09:00'));
    const paths = [`/business/services/${practice.service.id}`, `/business/staff/${practice.sara.id}`];
    clock = at('12T09:59');
    for (const path of paths) expectError(await practice.owner('DELETE', path), 409, 'HAS_APPOINTMENTS');
    expect((await practice.owner('GET', '/business/services')).body.services).toHaveLength(2);
    expect((await practice.owner('GET', '/business/staff')).body.staff).toHaveLength(1);
    expect((await practice.owner('DELETE', `/business/services/${extra.id}`)).status).toBe(204);
    // Someone else's gives 404 as before.
    const stranger = await newDentist();
    expectError(await stranger.owner('DELETE', paths[0]!), 404, 'SERVICE_NOT_FOUND');
    expectError(await stranger.owner('DELETE', paths[1]!), 404, 'STAFF_NOT_FOUND');
    clock = at('12T10:00');
    for (const path of paths) expect((await practice.owner('DELETE', path)).status).toBe(204);
    // The history stays.
    expect(await show(mine.id)).toEqual({ ...mine, canChange: false });
  });

  test.each(['cancelled', 'completed', 'no_show'])('an appointment that is %s does not block removing', async (status) => {
    await setStatus((await booked(at('12T09:00'))).id, status);
    expect((await practice.owner('DELETE', `/business/services/${practice.service.id}`)).status).toBe(204);
    expect((await practice.owner('DELETE', `/business/staff/${practice.sara.id}`)).status).toBe(204);
  });

  test('days off count the upcoming appointments that touch them, by the date at the practice', async () => {
    const karachi = await newDentist({}, ['00:00-23:59']); // Midnight there is 19:00 in UTC.
    const adam = await addColleague(karachi, 'Adam', ['00:00-23:59']);
    const mine = await booked(at('11T17:45'), {}, customer, karachi); // 22:45 on the 11th.
    await booked(at('11T19:00'), {}, customer, karachi); // 00:00 on the 12th.
    await booked(at('12T17:45'), {}, customer, karachi); // 22:45 on the 12th.
    await cancel((await booked(at('12T10:00'), {}, customer, karachi)).id);
    await booked(at('12T10:00'), { staffId: adam }, customer, karachi);
    const addDirectly = (start: string, end: string) =>
      pool.query(
        `INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at, price_cents, currency)
         VALUES ('Guest', $1, $2, $3, $4, 0, 'PKR')`,
        [karachi.sara.id, karachi.service.id, at(start), at(end)],
      );
    await addDirectly('13T18:30', '13T19:30'); // Runs from the 13th into the 14th.
    await addDirectly('15T18:00', '15T19:00'); // Ends exactly at the end of the 15th.

    const touched = async (first: number, last: number, staffId: string = karachi.sara.id) => {
      const body = { startDate: `2027-01-${first}`, endDate: `2027-01-${last}` };
      const res = await karachi.owner('POST', `/business/staff/${staffId}/time-off`, body);
      expect([res.status, res.body.daysOff]).toEqual([201, { id: expect.any(String), ...body }]);
      return res.body.appointmentCount;
    };
    expect(await touched(11, 11)).toBe(1);
    expect(await touched(12, 12)).toBe(2);
    expect(await touched(12, 12, adam)).toBe(1);
    expect([await touched(13, 13), await touched(14, 14), await touched(15, 15), await touched(16, 16)]).toEqual([1, 1, 1, 0]);
    expect(await touched(10, 31)).toBe(5);
    expect(await show(mine.id)).toEqual(mine); // Nothing moves or is cancelled.
    clock = at('11T18:45');
    expect(await touched(11, 11)).toBe(0); // It just ended.
  });
});
