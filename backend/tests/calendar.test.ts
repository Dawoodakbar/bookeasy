import { randomUUID } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import {
  addStaff,
  book as bookAt,
  call,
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
  type Api,
  type Practice,
} from './testApp.js';

/** A time in January 2027; the 10th is a Sunday. */
const at = (text: string) => `2027-01-${text}:00Z`;

/** The app under test, whose clock shows `clock`. */
let root: string;
let clock: string;
let practice: Practice;
let owner: Api;
let customer: Api;

const withClock = (api: Api): Api => (method, path, body) => api(method, path, body, root);
const APPOINTMENTS = '/business/appointments';

const guest = (startsAt: string, change = {}) => ({
  requestId: randomUUID(),
  serviceId: practice.service.id,
  staffId: practice.sara.id,
  startsAt,
  priceCents: practice.service.priceCents,
  currency: practice.currency,
  durationMin: practice.service.durationMin,
  guestName: 'Ali',
  guestPhone: null,
  ...change,
});
const add = (startsAt: string, change = {}, api = owner) => api('POST', APPOINTMENTS, guest(startsAt, change));
const added = async (...args: Parameters<typeof add>) => {
  const res = await add(...args);
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return res.body.appointment;
};
const bookAsCustomer = async (startsAt: string) => {
  const res = await bookAt(customer, practice, startsAt, {}, root);
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return res.body.appointment;
};
const show = async (id: string) => (await owner('GET', `${APPOINTMENTS}/${id}`)).body.appointment;
const move = (id: string, startsAt: string, staffId: string | null = null, api = owner) =>
  api('PUT', `${APPOINTMENTS}/${id}`, { staffId, startsAt });
const cancel = (id: string, api = owner) => api('POST', `${APPOINTMENTS}/${id}/cancel`);
const mark = (id: string, status: string, api = owner) => api('PUT', `${APPOINTMENTS}/${id}/status`, { status });
const week = async (query = '') => (await owner('GET', `${APPOINTMENTS}${query}`)).body;
const idsByDay = (body: any) =>
  Object.fromEntries(
    body.days.filter((day: any) => day.appointments.length).map((day: any) => [day.date, day.appointments.map((a: any) => a.id)]),
  );
const timesOf = (res: { body: any }) => res.body.days.flatMap((day: any) => day.slots.map((slot: any) => slot.startTime));

beforeAll(async () => {
  await startDefaultApp();
  root = await startApp({ now: () => new Date(clock) });
});
beforeEach(async () => {
  clock = at('10T00:00');
  await pool.query('TRUNCATE users CASCADE');
  practice = await newPractice({ timezone: UTC });
  owner = withClock(practice.owner);
  customer = withClock(await newUser('customer'));
});
afterAll(stopApps);

describe('access', () => {
  const X = randomUUID();
  test.each([
    ['GET', ''],
    ['POST', ''],
    ['GET', `/${X}`],
    ['PUT', `/${X}`],
    ['GET', `/${X}/slots`],
    ['POST', `/${X}/cancel`],
    ['PUT', `/${X}/status`],
  ] as const)('%s /business/appointments%s needs an owner', async (method, end) => {
    expectError(await call(method, `/api${APPOINTMENTS}${end}`, undefined, {}, root), 401, 'LOGIN_REQUIRED');
    expectError(await customer(method, APPOINTMENTS + end), 403, 'OWNERS_ONLY');
    expectError(await withClock(await newUser('owner'))(method, APPOINTMENTS + end), 404, 'BUSINESS_NOT_SET_UP');
  });

  test('GET /business/slots needs an owner', async () => {
    const path = `/business/slots?serviceId=${practice.service.id}`;
    expectError(await customer('GET', path), 403, 'OWNERS_ONLY');
  });

  test("another practice's appointment gives 404 everywhere and never shows up", async () => {
    const other = withClock((await newPractice({ timezone: UTC })).owner);
    const booked = await bookAsCustomer(at('12T09:00'));
    const mine = await show(booked.id);
    clock = at('12T09:30');
    for (const id of [mine.id, X, 'nope', '%00']) {
      for (const [method, end, body] of [
        ['GET', ''],
        ['GET', '/slots'],
        ['PUT', '', { staffId: null, startsAt: at('13T09:00') }],
        ['PUT', '', { staffId: null, startsAt: mine.startsAt }],
        ['POST', '/cancel'],
        ['PUT', '/status', { status: 'no_show' }],
      ] as const) {
        expectError(await other(method, `${APPOINTMENTS}/${id}${end}`, body), 404, 'APPOINTMENT_NOT_FOUND');
      }
    }
    expect(idsByDay((await other('GET', `${APPOINTMENTS}?date=2027-01-12`)).body)).toEqual({});
    expect(await show(mine.id)).toEqual({ ...mine, hasStarted: true });
  });

  test("another practice's service, staff and requestId mean nothing", async () => {
    const other = await newPractice({ timezone: UTC });
    const requestId = randomUUID();
    const mine = await added(at('12T09:00'), { requestId });
    const theirs = await added(
      at('12T09:00'),
      { requestId, serviceId: other.service.id, staffId: other.sara.id },
      withClock(other.owner),
    );
    expect(theirs.id).not.toBe(mine.id);
    expectError(await add(at('12T10:00'), { serviceId: other.service.id }), 404, 'SERVICE_NOT_FOUND');
    expectError(await add(at('12T10:00'), { staffId: other.sara.id }), 404, 'STAFF_NOT_FOUND');
    expectError(await owner('GET', `/business/slots?serviceId=${other.service.id}`), 404, 'SERVICE_NOT_FOUND');
  });
});

describe('week', () => {
  test('Monday to Sunday, today by default, ordered by start and then staff', async () => {
    const zoe = await addStaff(owner, [practice.service.id], 'Aaron');
    await setHours(practice.owner, zoe.id, everyDay('09:00-12:00'));
    const late = await added(at('12T10:00'));
    const sara = await added(at('12T09:00'));
    const aaron = await added(at('12T09:00'), { staffId: zoe.id });
    const sunday = await added(at('17T09:00'));
    const next = await added(at('18T09:00'));

    const now = await week(); // Sunday the 10th still belongs to the week of the 4th.
    expect(now.today).toBe('2027-01-10');
    expect(now.days.map((day: any) => day.date)).toEqual([4, 5, 6, 7, 8, 9, 10].map((day) => `2027-01-${`${day}`.padStart(2, '0')}`));
    expect(idsByDay(now)).toEqual({});
    for (const date of ['2027-01-11', '2027-01-14', '2027-01-17']) {
      expect(idsByDay(await week(`?date=${date}`))).toEqual({
        '2027-01-12': [aaron.id, sara.id, late.id],
        '2027-01-17': [sunday.id],
      });
    }
    expect(idsByDay(await week('?date=2027-01-18'))).toEqual({ '2027-01-18': [next.id] });
  });

  test('days and times are those of the practice', async () => {
    practice = await newPractice({ timezone: 'Pacific/Auckland' }, ['00:00-03:00']); // UTC+13 in January.
    owner = withClock(practice.owner);
    const { id } = await added('2027-01-10T11:00:00Z');
    const { today, days } = await week('?date=2027-01-11');
    expect(today).toBe('2027-01-10');
    expect(days[0].date).toBe('2027-01-11');
    expect(days[0].appointments).toEqual([
      expect.objectContaining({ id, date: '2027-01-11', startTime: '00:00', endTime: '01:00', timezone: 'Pacific/Auckland' }),
    ]);
  });

  test('shows cancelled ones, and those with staff who were removed', async () => {
    const one = await added(at('12T09:00'));
    await cancel(one.id);
    expect((await owner('DELETE', `/business/staff/${practice.sara.id}`)).status).toBe(204);
    const [shown] = (await week('?date=2027-01-12')).days[1].appointments;
    expect(shown).toMatchObject({ id: one.id, status: 'cancelled', staff: { name: 'Dr. Sara' } });
  });

  test('refuses bad dates', async () => {
    for (const date of ['1999-12-31', '2101-01-01', '2027-02-30', 'x', '']) {
      expectFields(await owner('GET', `${APPOINTMENTS}?date=${date}`), 'date');
    }
    for (const date of ['2000-01-01', '2100-12-31']) expect((await week(`?date=${date}`)).days).toHaveLength(7);
  });
});

describe('what the owner sees', () => {
  test('a guest', async () => {
    const appointment = await added(at('12T09:00'), { guestName: '  Ali Khan ', guestPhone: ' +92 (300) 123-4567 ' });
    expect(appointment).toEqual({
      id: appointment.id,
      status: 'booked',
      startsAt: at('12T09:00'),
      endsAt: at('12T10:00'),
      date: '2027-01-12',
      startTime: '09:00',
      endTime: '10:00',
      durationMin: 60,
      priceCents: 5000,
      currency: 'PKR',
      timezone: UTC,
      hasStarted: false,
      hasEnded: false,
      notice: null,
      person: { name: 'Ali Khan', email: null, phone: '+92 (300) 123-4567', isGuest: true, getsEmails: false },
      service: { id: practice.service.id, name: 'Check-up' },
      staff: { id: practice.sara.id, name: 'Dr. Sara' },
    });
    expect(await show(appointment.id)).toEqual(appointment);
  });

  test('a customer, with the email to reach them', async () => {
    const { email } = (await customer('GET', '/me')).body.user;
    const { id } = await bookAsCustomer(at('12T09:00'));
    expect((await show(id)).person).toEqual({ name: 'Test', email, phone: null, isGuest: false, getsEmails: true });
  });

  test('whether it has started and ended, to the moment', async () => {
    const { id } = await added(at('12T09:00'));
    for (const [time, hasStarted, hasEnded] of [
      ['12T08:59', false, false],
      ['12T09:00', true, false],
      ['12T09:59', true, false],
      ['12T10:00', true, true],
    ] as const) {
      clock = at(time);
      expect(await show(id)).toMatchObject({ hasStarted, hasEnded });
    }
  });
});

describe('walk-in or phone booking', () => {
  test('takes the time from customers, and theirs from the owner', async () => {
    await added(at('12T09:00'));
    expectError(await bookAt(customer, practice, at('12T09:00'), {}, root), 409, 'SLOT_TAKEN');
    await bookAsCustomer(at('12T10:00'));
    expectError(await add(at('12T10:00')), 409, 'SLOT_TAKEN');
  });

  test('the quarter of an hour that has just begun is free for the owner only', async () => {
    const ownerTimes = async () =>
      timesOf(await owner('GET', `/business/slots?serviceId=${practice.service.id}&from=2027-01-12&days=1`));
    const customerTimes = async () =>
      timesOf(await customer('GET', `/practices/${practice.id}/slots?serviceId=${practice.service.id}&from=2027-01-12&days=1`));
    clock = at('12T10:07');
    expect(await ownerTimes()).toEqual(['10:00', '10:15', '10:30', '10:45', '11:00']);
    expect(await customerTimes()).toEqual(['10:15', '10:30', '10:45', '11:00']);
    clock = at('12T10:15');
    expect((await ownerTimes())[0]).toBe('10:15');
    expectError(await add(at('12T10:00')), 409, 'SLOT_TAKEN');
    expect(await added(at('12T10:15'))).toMatchObject({ hasStarted: true, status: 'booked' });
  });

  test('just after midnight, today is still today', async () => {
    practice = await newPractice({ timezone: UTC }, ['00:00-02:00']);
    owner = withClock(practice.owner);
    clock = at('12T00:05');
    const res = await owner('GET', `/business/slots?serviceId=${practice.service.id}&days=1`);
    expect([res.body.today, timesOf(res)[0]]).toEqual(['2027-01-12', '00:00']);
    await added(at('12T00:00'));
  });

  test('only inside working hours, on the grid, and at most 90 days ahead', async () => {
    for (const time of [at('12T08:45'), at('12T09:05'), at('12T11:15'), '2027-04-11T09:00:00Z', '9999-12-31T09:00:00Z', '0000-01-01T00:00:00Z', at('09T09:00')]) {
      expectError(await add(time), 409, 'SLOT_TAKEN');
    }
    await added('2027-04-10T09:00:00Z');
  });

  test('anyone means whoever is free', async () => {
    const omar = await addStaff(owner, [practice.service.id], 'Omar');
    await setHours(practice.owner, omar.id, everyDay('09:00-12:00'));
    const names = [];
    for (let i = 0; i < 2; i++) names.push((await added(at('12T09:00'), { staffId: null })).staff.name);
    expect(names).toEqual(['Dr. Sara', 'Omar']);
    expectError(await add(at('12T09:00'), { staffId: null }), 409, 'SLOT_TAKEN');
  });

  test('has no limit of 10', async () => {
    for (let day = 11; day <= 21; day++) await added(at(`${day}T09:00`));
  });

  test('bad values give 400 and name every wrong field', async () => {
    expectFields(await owner('POST', APPOINTMENTS, {}), ...Object.keys(guest('')).sort((a, b) => order(a) - order(b)));
    for (const guestPhone of ['', '1234', 'call me', '1'.repeat(31), '+-().', 5]) {
      expectFields(await add(at('12T09:00'), { guestPhone }), 'guestPhone');
    }
    for (const guestName of [' ', 'a'.repeat(101), 'a\u0000b', null]) {
      expectFields(await add(at('12T09:00'), { guestName }), 'guestName');
    }
  });
  const order = (name: string) =>
    ['requestId', 'serviceId', 'staffId', 'startsAt', 'priceCents', 'currency', 'durationMin', 'guestName', 'guestPhone'].indexOf(name);

  test('checks in the order of the API doc', async () => {
    const requestId = randomUUID();
    const first = await added(at('12T09:00'), { requestId });
    const wrong = { priceCents: 1 };
    const again = await add(at('12T09:00'), { ...wrong, requestId, serviceId: randomUUID() });
    expect([again.status, again.body.appointment]).toEqual([200, first]);
    expectError(await add(at('12T09:00'), { ...wrong, serviceId: randomUUID() }), 404, 'SERVICE_NOT_FOUND');
    for (const change of [wrong, { currency: 'USD' }, { durationMin: 30 }]) {
      expectError(await add(at('12T09:00'), change), 409, 'SERVICE_CHANGED');
    }
    expectError(await add(at('12T09:00')), 409, 'SLOT_TAKEN');
  });
});

describe('move and cancel', () => {
  test('a customer can no longer, but the owner can, and the customer sees it', async () => {
    const { id } = await bookAsCustomer(at('12T09:00'));
    clock = at('12T08:00');
    expectError(await customer('POST', `/appointments/${id}/cancel`), 409, 'TOO_LATE');
    expect((await move(id, at('12T10:30'))).body.appointment).toMatchObject({ startTime: '10:30', endTime: '11:30' });
    expect((await customer('GET', `/appointments/${id}`)).body.appointment.startTime).toBe('10:30');
    expect((await cancel(id)).body.appointment.status).toBe('cancelled');
    expect((await customer('GET', `/appointments/${id}`)).body.appointment.status).toBe('cancelled');
    expect((await cancel(id)).status).toBe(200);
    expectError(await move(id, at('12T11:00')), 409, 'APPOINTMENT_CLOSED');
    expectError(await owner('GET', `${APPOINTMENTS}/${id}/slots`), 409, 'APPOINTMENT_CLOSED');
  });

  test('its slots count its own time as free, with the saved length', async () => {
    const { id } = await added(at('12T09:00'));
    await owner('PUT', `/business/services/${practice.service.id}`, { name: 'Check-up', durationMin: 120, priceCents: 1 });
    const res = await owner('GET', `${APPOINTMENTS}/${id}/slots?from=2027-01-12&days=1`);
    expect(timesOf(res)).toEqual(['09:00', '09:15', '09:30', '09:45', '10:00', '10:15', '10:30', '10:45', '11:00']);
    expect((await move(id, at('12T09:15'))).body.appointment).toMatchObject({ durationMin: 60, priceCents: 5000 });
  });

  test('somebody who is late can be moved after the start, also to now', async () => {
    const { id } = await added(at('12T09:00'));
    clock = at('12T09:20');
    expect((await move(id, at('12T09:15'))).body.appointment.startTime).toBe('09:15');
    clock = at('12T10:40');
    expect((await move(id, at('13T09:00'))).status).toBe(200);
  });

  test('to a taken time leaves the old one, and the same time changes nothing', async () => {
    const { id } = await added(at('12T09:00'));
    await added(at('12T10:00'));
    expectError(await move(id, at('12T10:00')), 409, 'SLOT_TAKEN');
    clock = at('14T00:00');
    expect((await move(id, at('12T09:00'))).body.appointment.startTime).toBe('09:00');
  });

  test('lets the owner clear someone out before removing them', async () => {
    const { id } = await bookAsCustomer(at('12T09:00'));
    expectError(await owner('DELETE', `/business/staff/${practice.sara.id}`), 409, 'HAS_APPOINTMENTS');
    await cancel(id);
    expect((await owner('DELETE', `/business/staff/${practice.sara.id}`)).status).toBe(204);
  });
});

describe('completed or no-show', () => {
  test('only from the start on, back and forth, and undone', async () => {
    const { id } = await bookAsCustomer(at('12T09:00'));
    clock = at('12T08:59');
    for (const status of ['completed', 'no_show']) expectError(await mark(id, status), 409, 'TOO_EARLY');
    expect((await mark(id, 'booked')).status).toBe(200);
    clock = at('12T09:00');
    for (const status of ['completed', 'completed', 'no_show', 'booked', 'no_show', 'completed']) {
      expect((await mark(id, status)).body.appointment.status).toBe(status);
      expect((await customer('GET', `/appointments/${id}`)).body.appointment.status).toBe(status);
    }
    expectError(await cancel(id), 409, 'APPOINTMENT_CLOSED');
    expectError(await move(id, at('13T09:00')), 409, 'APPOINTMENT_CLOSED');
  });

  test('a cancelled one stays cancelled, also when its time went to someone else', async () => {
    const { id } = await added(at('12T09:00'));
    await cancel(id);
    await added(at('12T09:00'));
    clock = at('12T09:30');
    for (const status of ['booked', 'completed', 'no_show']) expectError(await mark(id, status), 409, 'APPOINTMENT_CLOSED');
  });

  test('refuses anything else as a status', async () => {
    const { id } = await added(at('12T09:00'));
    for (const status of ['cancelled', 'BOOKED', '', null]) expectFields(await mark(id, status as string), 'status');
  });

  test('the time stays taken', async () => {
    const { id } = await added(at('12T09:00'));
    clock = at('12T09:05');
    await mark(id, 'no_show');
    expectError(await add(at('12T09:15')), 409, 'SLOT_TAKEN');
  });
});

describe('at the same moment', () => {
  const statuses = (results: { status: number }[]) => results.map((res) => res.status).sort();

  test('the owner and customers want one slot: exactly one gets it', async () => {
    const others = await Promise.all(Array.from({ length: 5 }, () => newUser('customer')));
    const results = await Promise.all([
      add(at('12T09:00')),
      ...others.map((one) => bookAt(one, practice, at('12T09:00'), {}, root)),
      add(at('12T09:00')),
    ]);
    expect(statuses(results)).toEqual([201, 409, 409, 409, 409, 409, 409]);
  });

  test('the same requestId books once, also with anyone', async () => {
    const omar = await addStaff(owner, [practice.service.id], 'Omar');
    await setHours(practice.owner, omar.id, everyDay('09:00-12:00'));
    const body = guest(at('12T09:00'), { staffId: null });
    const results = await Promise.all(Array.from({ length: 5 }, () => owner('POST', APPOINTMENTS, body)));
    expect(statuses(results)).toEqual([200, 200, 200, 200, 201]);
    expect(new Set(results.map((res) => res.body.appointment.id)).size).toBe(1);
  });

  test('the owner cancels just before the customer moves: it stays cancelled', async () => {
    const { id } = await bookAsCustomer(at('12T09:00'));
    const [cancelled, moved] = await inOrder(
      () => cancel(id),
      () => customer('PUT', `/appointments/${id}`, { staffId: null, startsAt: at('13T09:00') }),
    );
    expect(cancelled!.status).toBe(200);
    expectError(moved!, 409, 'APPOINTMENT_CLOSED');
  });

  test('the owner and the customer change many at once without waiting in a circle', async () => {
    const booked = [];
    for (let day = 12; day <= 17; day++) booked.push(await bookAsCustomer(at(`${day}T09:00`)));
    const results = await Promise.all(
      booked.flatMap(({ id }, i) => [
        move(id, at(`${12 + i}T10:00`)),
        customer('PUT', `/appointments/${id}`, { staffId: null, startsAt: at(`${12 + i}T11:00`) }),
        customer('GET', '/appointments'),
        add(at(`${12 + i}T09:00`)),
      ]),
    );
    expect(results.filter((res) => res.status >= 500)).toEqual([]);
  });
});
