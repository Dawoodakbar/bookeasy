import { randomUUID } from 'node:crypto';
import { afterAll, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import { addDays } from '../src/dates.js';
import {
  addService,
  addStaff,
  call,
  cleaning,
  dental,
  everyDay,
  expectError,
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

let customer: Api;
beforeAll(startDefaultApp);
beforeEach(async () => {
  await pool.query('TRUNCATE users CASCADE');
  customer = await newUser('customer');
});
afterAll(stopApps);

describe('access', () => {
  test.each(['', `/${randomUUID()}`, '/by-code/AAAAAA', `/${randomUUID()}/slots`])(
    '/practices%s needs a token',
    async (path) => expectError(await call('GET', `/api/practices${path}`), 401, 'LOGIN_REQUIRED'),
  );

  test('owners can look at practices too', async () => {
    const { owner, id } = await newPractice();
    expect((await owner('GET', '/practices')).body.practices).toHaveLength(1);
    expect((await owner('GET', `/practices/${id}`)).status).toBe(200);
  });
});

describe('request limit', () => {
  test('counts all /practices and /appointments paths together, per user, and nothing else', async () => {
    const { owner, id, code, service } = await newPractice();
    const root = await startApp({ practiceRateLimit: 4 });
    const get = (api: Api, path: string) => api('GET', path, undefined, root);
    const paths = [
      '/appointments',
      `/practices/${id}`,
      `/practices/by-code/${code}`,
      `/practices/${id}/slots?serviceId=${service.id}`,
    ];
    for (const path of paths) expect((await get(customer, path)).status, path).toBe(200);
    for (const path of paths) {
      const res = await get(customer, path);
      expectError(res, 429, 'RATE_LIMITED');
      expect(Number(res.headers.get('retry-after'))).toBeGreaterThan(0);
    }
    // Everyone here has the same IP address, but other users and other paths still work.
    expect((await get(owner, '/practices')).status).toBe(200);
    for (let i = 0; i < 6; i++) {
      expect((await get(customer, '/me')).status).toBe(200);
      expect((await get(customer, '/timezones')).status).toBe(200);
      expect((await get(owner, '/business')).status).toBe(200);
    }
    expect((await get(owner, '/practices')).status).toBe(200);
  });
});

describe('search', () => {
  const search = async (text?: string) => {
    const res = await customer('GET', `/practices${text === undefined ? '' : `?search=${encodeURIComponent(text)}`}`);
    expect(res.status).toBe(200);
    return res.body.practices.map((p: any) => p.name);
  };

  test('shows id, name and address only, ordered by name', async () => {
    const b = await newPractice({ name: 'bright Smiles' });
    await newPractice({ name: 'City Dental' });
    await newPractice({ name: 'Alpha' });
    const res = await customer('GET', '/practices');
    expect(res.body.practices[1]).toEqual({ id: b.id, name: 'bright Smiles', address: dental.address });
    expect(res.body.hasMore).toBe(false);
    expect(await search()).toEqual(['Alpha', 'bright Smiles', 'City Dental']);
    expect(await search('')).toHaveLength(3);
    expect(await search('   ')).toHaveLength(3);
  });

  test('every word must be in the name or the address, ignoring capitals', async () => {
    await newPractice({ name: 'Smile Dental', address: '5 Mall Road\nLahore' });
    await newPractice({ name: 'Smile Clinic', address: 'Clifton, Karachi' });
    expect(await search('SMILE')).toEqual(['Smile Clinic', 'Smile Dental']);
    expect(await search('  lahore   smile ')).toEqual(['Smile Dental']);
    expect(await search('smile lahore karachi')).toEqual([]);
    expect(await search('ental')).toEqual(['Smile Dental']);
    // The end of the name and the start of the address are not one word.
    expect(await search('dental5')).toEqual([]);
  });

  test('%, _ and \\ are ordinary characters', async () => {
    await newPractice({ name: 'Plain' });
    await newPractice({ name: '100% Smile_s \\o/' });
    for (const text of ['%', '_', '\\', '0%', 'e_s', '\\o', "100% \\o/"]) {
      expect(await search(text), text).toEqual(['100% Smile_s \\o/']);
    }
    for (const text of ['P%n', 'Pl_in', "'", '"; --']) expect(await search(text), text).toEqual([]);
  });

  test.each([
    ['101 characters', `search=${'a'.repeat(101)}`],
    ['a null character', 'search=a%00b'],
    ['sent twice', 'search=a&search=b'],
  ])('%s gives 400', async (_name, query) => {
    expectError(await customer('GET', `/practices?${query}`), 400, 'INVALID_INPUT');
  });

  test('odd but harmless values give no error', async () => {
    for (const query of [`search=++${'a'.repeat(100)}++`, 'search=%FF', 'search=%zz', 'search[]=a', 'other=1&other=2']) {
      expect((await customer('GET', `/practices?${query}`)).status, query).toBe(200);
    }
  });

  test('gives at most 50, and says when there are more', async () => {
    await pool.query(`
      WITH owners AS (
        INSERT INTO users (name, email, password_hash, role)
        SELECT 'O', n || '@many.test', 'x', 'owner' FROM generate_series(1, 50) n RETURNING id
      ), practices AS (
        INSERT INTO businesses (owner_id, name, address, timezone, currency)
        SELECT id, 'Many', 'Street', 'UTC', 'USD' FROM owners RETURNING id
      ), doctors AS (
        INSERT INTO staff (business_id, name) SELECT id, 'Dr.' FROM practices RETURNING id, business_id
      ), treatments AS (
        INSERT INTO services (business_id, name, duration_min, price_cents)
        SELECT id, 'S', 30, 0 FROM practices RETURNING id, business_id
      ), hours AS (
        INSERT INTO working_hours (staff_id, weekday, start_time, end_time) SELECT id, 1, '09:00', '10:00' FROM doctors
      )
      INSERT INTO staff_services SELECT doctors.id, treatments.id FROM doctors JOIN treatments USING (business_id)`);
    let { body } = await customer('GET', '/practices');
    expect([body.practices.length, body.hasMore]).toEqual([50, false]);
    await newPractice({ name: 'Zebra' });
    ({ body } = await customer('GET', '/practices'));
    expect([body.practices.length, body.hasMore]).toEqual([50, true]);
    expect(await search('zebra')).toEqual(['Zebra']);
  });
});

describe('practice page', () => {
  test('shows exactly what can be booked, by ID and by code', async () => {
    const { owner, service, sara, id, code } = await newPractice();
    const whitening = await addService(owner, { name: 'Bleaching' });
    await addService(owner, { name: 'Offered by nobody' });
    const onlyLazy = await addService(owner, { name: 'Offered by someone without hours' });
    const archivedService = await addService(owner, { name: 'Archived' });
    await owner('PUT', `/business/staff/${sara.id}`, {
      name: 'Dr. Sara',
      serviceIds: [service.id, whitening.id, archivedService.id],
    });
    await addStaff(owner, [onlyLazy.id, service.id], 'Without hours');
    const idle = await addStaff(owner, [], 'Without services');
    await setHours(owner, idle.id, everyDay('09:00-10:00'));
    const onlyArchived = await addStaff(owner, [archivedService.id], 'Only an archived service');
    await setHours(owner, onlyArchived.id, everyDay('09:00-10:00'));
    const gone = await addStaff(owner, [service.id], 'Archived');
    await setHours(owner, gone.id, everyDay('09:00-10:00'));
    const adam = await addStaff(owner, [service.id], 'dr. Adam');
    await setHours(owner, adam.id, everyDay('09:00-10:00'));
    await owner('DELETE', `/business/services/${archivedService.id}`);
    await owner('DELETE', `/business/staff/${gone.id}`);

    const practice = {
      id,
      ...dental,
      services: [whitening, service],
      staff: [
        { id: adam.id, name: 'dr. Adam', serviceIds: [service.id] },
        { id: sara.id, name: 'Dr. Sara', serviceIds: [whitening.id, service.id] },
      ],
    };
    const res = await customer('GET', `/practices/${id}`);
    expect([res.status, res.body]).toEqual([200, { practice }]);
    expect((await customer('GET', `/practices/by-code/${code}`)).body).toEqual({ practice });
    expect((await customer('GET', `/practices/by-code/${code.toLowerCase()}`)).body).toEqual({ practice });
  });

  test.each(['nope', randomUUID(), '%00', '%zz', 'by-code'])('ID %s gives 404', async (id) => {
    await newPractice();
    const code = id === '%zz' ? 'PATH_NOT_FOUND' : 'PRACTICE_NOT_FOUND';
    expectError(await customer('GET', `/practices/${id}`), 404, code);
    expectError(await customer('GET', `/practices/${id}/slots?serviceId=${randomUUID()}`), 404, code);
  });

  test.each(['AAAAA', 'AAAAAAA', 'AAAAA0', 'AAAAAL', '%00AAAAA', '%zz', 'AAAAA%0A', '%25%25%25%25%25%25'])(
    'code %s gives 404',
    async (code) => {
      const res = await customer('GET', `/practices/by-code/${code}`);
      expectError(res, 404, code === '%zz' ? 'PATH_NOT_FOUND' : 'PRACTICE_NOT_FOUND');
    },
  );

  test('a well-formed code nobody has gives 404', async () => {
    const { code } = await newPractice();
    const unknown = code === 'AAAAAA' ? 'BBBBBB' : 'AAAAAA';
    expectError(await customer('GET', `/practices/by-code/${unknown}`), 404, 'PRACTICE_NOT_FOUND');
  });

  test.each<[string, (p: Practice) => Promise<unknown>]>([
    ['no working hours', (p) => setHours(p.owner, p.sara.id, [])],
    ['no services offered', (p) => p.owner('PUT', `/business/staff/${p.sara.id}`, { name: 'S', serviceIds: [] })],
    ['its service archived', (p) => p.owner('DELETE', `/business/services/${p.service.id}`)],
    ['its staff archived', (p) => p.owner('DELETE', `/business/staff/${p.sara.id}`)],
  ])('a practice with %s is hidden everywhere', async (_name, breakIt) => {
    const practice = await newPractice();
    const slots = `/practices/${practice.id}/slots?serviceId=${practice.service.id}`;
    expect((await customer('GET', slots)).status).toBe(200);
    await breakIt(practice);
    expect((await customer('GET', '/practices')).body).toEqual({ practices: [], hasMore: false });
    for (const path of [`/practices/${practice.id}`, `/practices/by-code/${practice.code}`, slots]) {
      expectError(await customer('GET', path), 404, 'PRACTICE_NOT_FOUND');
    }
    expect((await practice.owner('GET', '/business')).body.business.bookable).toBe(false);
  });
});

describe('slots', () => {
  /** Asks an app whose clock is fixed. */
  const slotsAt = (now: string) => async (practice: Practice, query: Record<string, unknown> = {}) => {
    const root = await startApp({ now: () => new Date(now) });
    const params = new URLSearchParams({ serviceId: practice.service.id, ...query } as Record<string, string>);
    return customer('GET', `/practices/${practice.id}/slots?${params}`, undefined, root);
  };
  const slots = slotsAt('2027-01-10T00:00:00Z');
  const times = (res: { body: any }) => res.body.days.map((day: any) => day.slots.map((slot: any) => slot.startTime));

  const book = (practice: Practice, staffId: string, startsAt: string, endsAt: string, status = 'booked') =>
    pool.query(
      `INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at, status, price_cents, currency)
       VALUES ('Guest', $1, $2, $3, $4, $5, 5000, 'PKR')`,
      [staffId, practice.service.id, startsAt, endsAt, status],
    );

  test('the example in spec.md: 9:00, 10:30, 10:45, 11:00', async () => {
    const practice = await newPractice({ timezone: 'Asia/Karachi' });
    await book(practice, practice.sara.id, '2027-01-12T05:00:00Z', '2027-01-12T05:30:00Z');
    const res = await slots(practice, { from: '2027-01-12', days: 1 });
    expect(res.status).toBe(200);
    const slot = (startsAt: string, startTime: string) => ({ startsAt, startTime, staffIds: [practice.sara.id] });
    expect(res.body).toEqual({
      today: '2027-01-10',
      lastDate: '2027-04-10',
      days: [
        {
          date: '2027-01-12',
          slots: [
            slot('2027-01-12T04:00:00Z', '09:00'),
            slot('2027-01-12T05:30:00Z', '10:30'),
            slot('2027-01-12T05:45:00Z', '10:45'),
            slot('2027-01-12T06:00:00Z', '11:00'),
          ],
        },
      ],
    });
  });

  test('lists 7 days from today by default, each with its own weekday', async () => {
    const practice = await newPractice();
    await setHours(practice.owner, practice.sara.id, [{ weekday: 2, startTime: '09:00', endTime: '10:00' }]);
    const res = await slots(practice); // 10 January 2027 is a Sunday.
    expect(res.body.days.map((day: any) => day.date)).toEqual(
      ['10', '11', '12', '13', '14', '15', '16'].map((day) => `2027-01-${day}`),
    );
    expect(times(res)).toEqual([[], [], ['09:00'], [], [], [], []]);
  });

  test('touching periods count as one, a break does not', async () => {
    const touching = await newPractice({}, ['09:00-10:00', '10:00-11:00'], 90);
    expect(times(await slots(touching, { from: '2027-01-12', days: 1 }))).toEqual([['09:00', '09:15', '09:30']]);
    const withBreak = await newPractice({}, ['09:00-10:00', '10:30-11:30']);
    expect(times(await slots(withBreak, { from: '2027-01-12', days: 1 }))).toEqual([['09:00', '10:30']]);
  });

  test('days off, both dates included, have no slots', async () => {
    const practice = await newPractice({}, ['09:00-10:00']);
    await pool.query("INSERT INTO time_off (staff_id, start_date, end_date) VALUES ($1, '2027-01-12', '2027-01-13')", [
      practice.sara.id,
    ]);
    expect(times(await slots(practice, { from: '2027-01-11', days: 4 }))).toEqual([['09:00'], [], [], ['09:00']]);
  });

  test("one person's days off do not affect a colleague", async () => {
    const practice = await newPractice({}, ['09:00-10:00']);
    const lee = await addStaff(practice.owner, [practice.service.id], 'Dr. Lee');
    await setHours(practice.owner, lee.id, everyDay('09:00-10:00'));
    const query = { from: '2027-01-11', days: 4 };
    const leeBefore = (await slots(practice, { ...query, staffId: lee.id })).body;
    const off = { startDate: '2027-01-12', endDate: '2027-01-13' };
    await pool.query('INSERT INTO time_off (staff_id, start_date, end_date) VALUES ($1, $2, $3)', [
      practice.sara.id, off.startDate, off.endDate,
    ]);

    const both = [lee.id, practice.sara.id];
    const anyone = (await slots(practice, query)).body.days.map((day: any) => day.slots.map((s: any) => s.staffIds));
    expect(anyone).toEqual([[both], [[lee.id]], [[lee.id]], [both]]);
    expect(leeBefore.days.map((day: any) => day.slots.length)).toEqual([1, 1, 1, 1]);
    expect((await slots(practice, { ...query, staffId: lee.id })).body).toEqual(leeBefore);
    expect(times(await slots(practice, { ...query, staffId: practice.sara.id }))).toEqual([['09:00'], [], [], ['09:00']]);
  });

  test('back-to-back appointments, and ones that overlap the edges of the day, block; cancelled ones do not', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-13:00'], 30);
    const add = (start: string, end: string, status?: string) =>
      book(practice, practice.sara.id, `2027-01-${start}:00Z`, `2027-01-${end}:00Z`, status);
    await add('12T08:30', '12T09:30');
    await add('12T10:00', '12T10:30', 'completed');
    await add('12T10:30', '12T11:00', 'no_show');
    await add('12T11:00', '12T11:30', 'cancelled');
    await add('12T12:00', '12T14:00');
    expect(times(await slots(practice, { from: '2027-01-12', days: 1 }))).toEqual([['09:30', '11:00', '11:15', '11:30']]);
  });

  test('an appointment lasting for days blocks all of them', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-10:00']);
    await book(practice, practice.sara.id, '2027-01-01T00:00:00Z', '2027-01-13T09:00:00Z');
    expect(times(await slots(practice, { from: '2027-01-11', days: 3 }))).toEqual([[], [], ['09:00']]);
  });

  test('anyone merges staff by name; staffId gives one person', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-10:30']);
    const adam = await addStaff(practice.owner, [practice.service.id], 'dr. Adam');
    await setHours(practice.owner, adam.id, everyDay('09:15-11:00'));
    const other = await addService(practice.owner, { name: 'Other' });
    const lee = await addStaff(practice.owner, [other.id], 'Dr. Lee');
    await setHours(practice.owner, lee.id, everyDay('09:00-17:00'));
    await book(practice, practice.sara.id, '2027-01-13T09:00:00Z', '2027-01-13T10:30:00Z');

    const query = { from: '2027-01-12', days: 2 };
    const res = await slots(practice, query);
    const [a, s] = [adam.id, practice.sara.id];
    expect(res.body.days.map((day: any) => day.slots.map((x: any) => [x.startTime, x.staffIds]))).toEqual([
      [['09:00', [s]], ['09:15', [a, s]], ['09:30', [a, s]], ['09:45', [a]], ['10:00', [a]]],
      [['09:15', [a]], ['09:30', [a]], ['09:45', [a]], ['10:00', [a]]],
    ]);
    const one = await slots(practice, { ...query, staffId: s });
    expect(times(one)).toEqual([['09:00', '09:15', '09:30'], []]);
    expect(one.body.days[0].slots[1].staffIds).toEqual([s]);
    // Dr. Lee exists but does not offer this service.
    expectError(await slots(practice, { staffId: lee.id }), 404, 'STAFF_NOT_FOUND');
  });

  test('only shows starts later than now', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-10:30']);
    const day = { from: '2027-01-12', days: 1 };
    expect(times(await slotsAt('2027-01-12T09:14:59Z')(practice, day))).toEqual([['09:15', '09:30']]);
    expect(times(await slotsAt('2027-01-12T09:15:00Z')(practice, day))).toEqual([['09:30']]);
  });

  // Midnight is at 10:00 UTC in Kiritimati (+14) and at 11:00 UTC in Pago Pago (-11).
  // A second before midnight, today's 22:00 has already passed.
  test.each([
    ['Pacific/Kiritimati', '2027-01-12T10:00:00Z', '2027-01-13', '2027-04-13', ['22:00']],
    ['Pacific/Kiritimati', '2027-01-12T09:59:59Z', '2027-01-12', '2027-04-12', []],
    ['Pacific/Pago_Pago', '2027-01-12T10:59:59Z', '2027-01-11', '2027-04-11', []],
    ['Pacific/Pago_Pago', '2027-01-12T11:00:00Z', '2027-01-12', '2027-04-12', ['22:00']],
  ])('in %s at %s today is %s and the last day is %s', async (timezone, now, today, lastDate, leftToday) => {
    const practice = await newPractice({ timezone }, ['22:00-23:00']);
    const ask = slotsAt(now);
    const first = await ask(practice, { days: 1 });
    expect(first.body).toMatchObject({ today, lastDate, days: [{ date: today }] });
    const start = await ask(practice, { from: addDays(today, -1), days: 3 });
    expect(times(start)).toEqual([[], leftToday, ['22:00']]);
    const end = await ask(practice, { from: addDays(lastDate, -1), days: 3 });
    expect(end.body.days.map((day: any) => day.date)).toEqual([-1, 0, 1].map((n) => addDays(lastDate, n)));
    expect(times(end)).toEqual([['22:00'], ['22:00'], []]);
  });

  describe('when the clocks change', () => {
    const day = async (timezone: string, date: string, periods: string[], minutes: number) => {
      const practice = await newPractice({ timezone }, periods, minutes);
      const res = await slotsAt(`${date.slice(0, 8)}01T00:00:00Z`)(practice, { from: date, days: 1 });
      return res.body.days[0].slots.map((slot: any) => `${slot.startTime} ${slot.startsAt.slice(11, 16)}`);
    };

    test('forward in New York: 02:00 to 03:00 is skipped, and 60 minutes stay 60 minutes', async () => {
      expect(await day('America/New_York', '2027-03-14', ['01:00-04:00'], 60)).toEqual([
        '01:00 06:00', '01:15 06:15', '01:30 06:30', '01:45 06:45', '03:00 07:00',
      ]);
      expect(await day('America/New_York', '2027-03-14', ['02:00-03:00'], 15)).toEqual([]);
      expect(await day('America/New_York', '2027-03-14', ['02:30-03:30'], 15)).toEqual(['03:00 07:00', '03:15 07:15']);
    });

    test('back in New York: 01:00 to 02:00 happens twice', async () => {
      expect(await day('America/New_York', '2027-11-07', ['00:30-02:30'], 60)).toEqual([
        '00:30 04:30', '00:45 04:45', '01:00 05:00', '01:15 05:15', '01:30 05:30', '01:45 05:45',
        '01:00 06:00', '01:15 06:15', '01:30 06:30',
      ]);
    });

    test('by half an hour in Lord Howe', async () => {
      // Back from +11:00 to +10:30 at 02:00 on 4 April; forward again on 3 October.
      expect(await day('Australia/Lord_Howe', '2027-04-04', ['01:00-02:30'], 60)).toEqual([
        '01:00 14:00', '01:15 14:15', '01:30 14:30', '01:45 14:45', '01:30 15:00',
      ]);
      expect(await day('Australia/Lord_Howe', '2027-10-03', ['01:30-03:30'], 60)).toEqual([
        '01:30 15:00', '01:45 15:15', '02:30 15:30',
      ]);
    });

    test('9 to 10 stays 9 to 10 in the days around a change', async () => {
      const practice = await newPractice({ timezone: 'Europe/London' }, ['09:00-10:00']);
      const res = await slotsAt('2027-03-20T00:00:00Z')(practice, { from: '2027-03-26', days: 4 });
      expect(res.body.days.map((d: any) => d.slots[0])).toEqual(
        ['26T09', '27T09', '28T08', '29T08'].map((text) => ({
          startsAt: `2027-03-${text}:00:00Z`, startTime: '09:00', staffIds: [practice.sara.id],
        })),
      );
    });

    test('from 23:00 to midnight in Greenland: two periods become one, whichever dates are asked for', async () => {
      const practice = await newPractice({ timezone: 'America/Godthab' }, ['00:00-02:00', '21:30-23:59']);
      const ask = slotsAt('2027-03-20T00:00:00Z');
      const both = (await ask(practice, { from: '2027-03-27', days: 2 })).body.days;
      expect(both[0].slots.at(-1).startTime).toBe('22:45'); // Ends at 00:45, one real hour later.
      expect((await ask(practice, { from: '2027-03-27', days: 1 })).body.days).toEqual([both[0]]);
      expect((await ask(practice, { from: '2027-03-28', days: 1 })).body.days).toEqual([both[1]]);
    });

    test('a midnight that does not exist (Cairo)', async () => {
      // On 30 April 2027 Egypt goes from 00:00 straight to 01:00.
      expect(await day('Africa/Cairo', '2027-04-30', ['00:00-02:00'], 60)).toEqual(['01:00 22:00']);
    });
  });

  test('a service or staff member of another practice gives 404', async () => {
    const [mine, other] = [await newPractice(), await newPractice()];
    expectError(await slots(mine, { serviceId: other.service.id }), 404, 'SERVICE_NOT_FOUND');
    expectError(await slots(mine, { staffId: other.sara.id }), 404, 'STAFF_NOT_FOUND');
    expectError(await slots(mine, { serviceId: randomUUID() }), 404, 'SERVICE_NOT_FOUND');
    expectError(await slots(mine, { staffId: randomUUID() }), 404, 'STAFF_NOT_FOUND');
  });

  test('archived services and staff give 404, though others can still be booked', async () => {
    const practice = await newPractice();
    const adam = await addStaff(practice.owner, [practice.service.id], 'Dr. Adam');
    await setHours(practice.owner, adam.id, everyDay('09:00-10:00'));
    const extra = await addService(practice.owner, cleaning);
    await practice.owner('PUT', `/business/staff/${adam.id}`, { name: 'Dr. Adam', serviceIds: [practice.service.id, extra.id] });
    await practice.owner('DELETE', `/business/services/${extra.id}`);
    expectError(await slots(practice, { serviceId: extra.id }), 404, 'SERVICE_NOT_FOUND');
    await practice.owner('DELETE', `/business/staff/${practice.sara.id}`);
    expectError(await slots(practice, { staffId: practice.sara.id }), 404, 'STAFF_NOT_FOUND');
    const res = await slots(practice, { from: '2027-01-12', days: 1 });
    expect(res.body.days[0].slots).toMatchObject([{ startTime: '09:00', staffIds: [adam.id] }]);
  });

  test('refuses bad values with 400', async () => {
    const { id, service, sara } = await newPractice();
    const ok = `serviceId=${service.id}`;
    const bad = [
      '', 'serviceId=', 'serviceId=nope', 'serviceId=%00', `${ok}&${ok}`, `serviceId[]=${service.id}`,
      `${ok}&staffId=`, `${ok}&staffId=nope`, `${ok}&staffId=${sara.id}&staffId=${sara.id}`,
      ...['', '2027-02-30', '2027-1-1', 'today', '%00', '2027-01-12T00:00:00Z', '-2027-01-01', '2027-01-12&from=2027-01-13']
        .map((from) => `${ok}&from=${from}`),
      ...['', '0', '32', '-1', '1.5', '7x', '+7', '1e1', '%00', '07', '7&days=7'].map((days) => `${ok}&days=${days}`),
      `${ok}&from=9999-12-31&days=2`,
    ];
    for (const query of bad) {
      expectError(await customer('GET', `/practices/${id}/slots?${query}`), 400, 'INVALID_INPUT');
    }
  });

  test('accepts capitals in IDs, 1 and 31 days, and very old or far dates', async () => {
    const practice = await newPractice();
    expect((await slots(practice, { serviceId: practice.service.id.toUpperCase() })).status).toBe(200);
    for (const [from, days, last] of [
      ['0000-01-01', 1, '0000-01-01'],
      ['2027-01-10', 31, '2027-02-09'],
      ['9999-12-31', 1, '9999-12-31'],
      ['9999-12-01', 31, '9999-12-31'],
    ] as const) {
      const res = await slots(practice, { from, days });
      expect(res.status, from).toBe(200);
      expect(res.body.days).toHaveLength(days);
      expect(res.body.days.at(-1).date).toBe(last);
    }
  });
});
