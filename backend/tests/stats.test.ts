import { afterAll, beforeAll, beforeEach, expect, test } from 'vitest';
import {
  addStaff, call, expectError, expectFields, newPractice, newUser, pool, startApp, startDefaultApp, stopApps, UTC,
  type Api, type Practice,
} from './testApp.js';

let root: string;
let clock: string;
let practice: Practice;
let owner: Api;

const withClock = (api: Api): Api => (method, path, body) => api(method, path, body, root);
const stats = async (query = '', api = owner) => {
  const res = await api('GET', `/business/stats${query}`);
  expect(res.status, JSON.stringify(res.body)).toBe(200);
  return res.body;
};
/** Straight into the database, because these are often in the past. */
const add = (startsAt: string, status = 'booked', staffId = practice.sara.id, minutes = 60) =>
  pool.query(
    `INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at, status, price_cents, currency)
     VALUES ('Ali', $1, $2, $3, $3::timestamptz + $5 * interval '1 minute', $4, 5000, 'PKR')`,
    [staffId, practice.service.id, startsAt, status, minutes],
  );
const none = { total: 0, completed: 0, noShow: 0, notMarked: 0, upcoming: 0, cancelled: 0 };

beforeAll(async () => {
  await startDefaultApp();
  root = await startApp({ now: () => new Date(clock) });
});
beforeEach(async () => {
  clock = '2027-01-28T10:30:00Z'; // A Thursday.
  await pool.query('TRUNCATE users CASCADE');
  practice = await newPractice({ timezone: UTC });
  owner = withClock(practice.owner);
});
afterAll(stopApps);

test('needs an owner with a practice', async () => {
  expectError(await call('GET', '/api/business/stats', undefined, {}, root), 401, 'LOGIN_REQUIRED');
  expectError(await withClock(await newUser('customer'))('GET', '/business/stats'), 403, 'OWNERS_ONLY');
  expectError(await withClock(await newUser('owner'))('GET', '/business/stats'), 404, 'BUSINESS_NOT_SET_UP');
});

test('a new practice has zeros, for the last four weeks', async () => {
  expect(await stats()).toEqual({ today: '2027-01-28', from: '2027-01-01', to: '2027-01-28', bookings: none, firstNotMarked: null, hours: [] });
});

test('counts every status, and the parts add up', async () => {
  await add('2027-01-25T09:00:00Z', 'completed'); // Monday
  await add('2027-01-18T09:45:00Z', 'completed');
  await add('2027-01-25T11:00:00Z', 'no_show');
  await add('2027-01-26T09:00:00Z', 'cancelled');
  await add('2027-01-28T09:30:00Z'); // Over exactly now, so it should be marked.
  await add('2027-01-28T10:30:00Z'); // Going on.
  expect(await stats()).toMatchObject({
    bookings: { total: 5, completed: 2, noShow: 1, notMarked: 1, upcoming: 1, cancelled: 1 },
    hours: [
      { weekday: 1, hour: 9, count: 2 },
      { weekday: 1, hour: 11, count: 1 },
      { weekday: 4, hour: 9, count: 1 },
      { weekday: 4, hour: 10, count: 1 },
    ],
  });
});

test('says which day has the first visit to mark', async () => {
  await add('2027-01-26T09:00:00Z');
  await add('2027-01-20T11:00:00Z');
  await add('2027-01-27T09:00:00Z');
  await add('2027-01-19T09:00:00Z', 'completed');
  expect((await stats()).firstNotMarked).toBe('2027-01-20');
  expect((await stats('?days=3')).firstNotMarked).toBe('2027-01-26');
});

test('includes the first and last day, and nothing outside them', async () => {
  for (const time of ['09T23:59:59', '10T00:00:00', '12T23:59:00', '13T00:00:00']) await add(`2027-01-${time}Z`, 'completed', undefined, 0.01);
  expect((await stats('?from=2027-01-10&to=2027-01-12')).bookings.total).toBe(2);
  expect((await stats('?from=2027-01-13&to=2027-01-13')).bookings.total).toBe(1);
  clock = '2027-01-12T10:00:00Z';
  expect(await stats('?days=1')).toMatchObject({ from: '2027-01-12', to: '2027-01-12', bookings: { total: 1 } });
  expect(await stats('?days=3')).toMatchObject({ from: '2027-01-10', bookings: { total: 2 } });
});

test('chosen dates can be in the future', async () => {
  await add('2027-02-10T09:00:00Z');
  expect((await stats('?from=2027-02-01&to=2027-02-28')).bookings).toEqual({ ...none, total: 1, upcoming: 1 });
});

test("days, weekdays and hours are on the practice's clock", async () => {
  practice = await newPractice({ timezone: 'Asia/Karachi' });
  const api = withClock(practice.owner);
  await add('2027-01-24T19:30:00Z', 'completed'); // Monday 00:30 in Karachi.
  clock = '2027-01-25T20:00:00Z'; // Tuesday there.
  expect(await stats('?days=1', api)).toMatchObject({ today: '2027-01-26', bookings: none });
  expect((await stats('?from=2027-01-25&to=2027-01-25', api)).hours).toEqual([{ weekday: 1, hour: 0, count: 1 }]);
});

test('the hour stays right when the clocks change', async () => {
  practice = await newPractice({ timezone: 'America/New_York' });
  await add('2027-03-13T14:00:00Z', 'completed'); // Saturday 9:00, winter time.
  await add('2027-03-15T13:00:00Z', 'completed'); // Monday 9:00, summer time.
  const { hours } = await stats('?from=2027-03-13&to=2027-03-15', withClock(practice.owner));
  expect(hours).toEqual([{ weekday: 1, hour: 9, count: 1 }, { weekday: 6, hour: 9, count: 1 }]);
});

test('keeps counting staff who left, and never counts another practice', async () => {
  const ali = await addStaff(practice.owner, [practice.service.id], 'Dr. Ali');
  await add('2027-01-20T09:00:00Z', 'completed', ali.id);
  expect((await owner('DELETE', `/business/staff/${ali.id}`)).status).toBe(204);
  expect((await stats()).bookings.total).toBe(1);
  const other = await newPractice({ timezone: UTC });
  expect((await stats('', withClock(other.owner))).bookings).toEqual(none);
});

test.each([
  ['?days=0', 'days'],
  ['?days=367', 'days'],
  ['?days=1.5', 'days'],
  ['?days=', 'days'],
  ['?days=1&days=2', 'days'],
  ['?days=7&from=2027-01-01&to=2027-01-02', 'days'],
  ['?days=7&to=2027-01-02', 'days'],
  ['?from=2027-01-01', 'to'],
  ['?to=2027-01-01', 'from'],
  ['?from=2027-01-02&to=2027-01-01', 'to'],
  ['?from=2027-01-01&to=2028-01-02', 'to'],
  ['?from=2027-02-30&to=2027-03-01', 'from'],
  ['?from=1999-12-31&to=2101-01-01', 'from', 'to'],
])('refuses %s', async (query, ...fields) => {
  expectFields(await owner('GET', `/business/stats${query}`), ...fields);
});

test('allows the longest period', async () => {
  expect(await stats('?days=366')).toMatchObject({ from: '2026-01-28' });
  expect(await stats('?from=2027-01-01&to=2028-01-01')).toMatchObject({ to: '2028-01-01' });
});
