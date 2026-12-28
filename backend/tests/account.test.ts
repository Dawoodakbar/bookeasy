import { afterAll, beforeAll, beforeEach, describe, expect, test } from 'vitest';
import { codeFor } from '../src/accountCodes.js';
import { createPool } from '../src/database.js';
import { queueReminders, sendNextEmail } from '../src/emails.js';
import type { Mail } from '../src/mailer.js';
import {
  book as bookAt, call, errorBody, expectError, expectFields, newPractice, newUser, pool, SECRET, startApp, startDefaultApp,
  stopApps, UTC, waitingForLock, type Api, type Practice,
} from './testApp.js';
import { testDatabaseUrl } from './testDatabase.js';

const at = (text: string) => `2027-01-${text}:00Z`;
const EMAIL = 'sara@example.test';
const PASSWORD = 'correct horse';
const sara = { name: 'Buy now at evil.example', email: EMAIL, password: PASSWORD, role: 'customer' };

const appPool = createPool(testDatabaseUrl());
let root: string;
let clock: string;
let sent: Mail[];

const now = () => new Date(clock);
const post = (path: string, body: unknown = {}, token?: string) =>
  call('POST', `/api${path}`, body, token ? { Authorization: `Bearer ${token}` } : {}, root);
const me = (token: string) => call('GET', '/api/me', undefined, { Authorization: `Bearer ${token}` }, root);
const signUp = async (change = {}) => (await post('/auth/signup', { ...sara, ...change })).body.token as string;
const login = (password: string, email = EMAIL) => post('/auth/login', { email, password });

/** Sends all that is waiting, and returns it. */
async function mails() {
  const before = sent.length;
  const send = async (mail: Mail) => {
    sent.push(mail);
    return { result: 'sent' as const };
  };
  await queueReminders(appPool, now());
  while (await sendNextEmail({ pool: appPool, send, secret: SECRET, now, log: () => {} }));
  return sent.slice(before);
}
const codeIn = (mail: Mail | undefined) => /^\d{4} \d{4}$/m.exec(mail!.text)![0];
const newCode = async () => codeIn((await mails()).at(-1));
/** Eight digits that are certainly not the code. */
const wrong = (code: string) => (code.startsWith('1') ? '2' : '1') + code.slice(1);

beforeAll(async () => {
  await startDefaultApp();
  root = await startApp({ now });
});
beforeEach(async () => {
  clock = at('10T08:00');
  sent = [];
  await pool.query('TRUNCATE users CASCADE');
});
afterAll(async () => {
  await appPool.end();
  await stopApps();
});

describe('confirming the email', () => {
  test('works with the code that sign up sends', async () => {
    const token = await signUp();
    const [mail, ...more] = await mails();
    expect(more).toEqual([]);
    expect(mail).toMatchObject({ kind: 'confirm_email', to: { name: '', address: EMAIL } });
    const res = await post('/account/confirm-email', { code: codeIn(mail) }, token);
    expect(res).toMatchObject({ status: 200, body: { user: { email: EMAIL, emailConfirmed: true } } });
    expect((await me(token)).body).toEqual(res.body);
    // An answer that got lost: the same again is fine, and asking for a code sends none.
    expect((await post('/account/confirm-email', { code: codeIn(mail) }, token)).status).toBe(200);
    expect((await post('/account/email-code', {}, token)).status).toBe(204);
    expect(await mails()).toEqual([]);
  });

  test('the emails never have the name, because a stranger can choose it', async () => {
    await signUp();
    await post('/auth/forgot-password', { email: EMAIL });
    const all = await mails();
    expect(all.map((mail) => mail.kind).sort()).toEqual(['confirm_email', 'reset_password']);
    expect(JSON.stringify(all)).not.toContain('evil');
    expect(all.map((mail) => mail.subject).join()).not.toMatch(/\d{4}/);
  });

  test('the code is nowhere in the database', async () => {
    await signUp();
    const code = (await newCode()).replace(' ', '');
    const { rows } = await pool.query('SELECT to_jsonb(account_codes) AS a, to_jsonb(emails) AS b FROM account_codes, emails');
    expect(JSON.stringify(rows)).not.toContain(code);
    expect(codeFor('another secret', rows[0].a.id)).not.toBe(code);
  });

  test('ignores spaces, and rejects what is not a code', async () => {
    const token = await signUp();
    const code = await newCode();
    for (const bad of [undefined, 7, '', '1234', '123456789', 'abcdefgh']) {
      expectFields(await post('/account/confirm-email', { code: bad }, token), 'code');
    }
    expect((await post('/account/confirm-email', { code: ` ${code.replace(' ', '-')} ` }, token)).status).toBe(200);
  });

  test('a code of somebody else, or for a new password, does not work', async () => {
    const token = await signUp();
    await mails();
    await signUp({ email: 'lee@example.test' });
    const theirs = await newCode();
    await post('/auth/forgot-password', { email: EMAIL });
    const other = await newCode();
    for (const code of [theirs, other]) expectFields(await post('/account/confirm-email', { code }, token), 'code');
  });

  test('five wrong tries end a code, and a new one works', async () => {
    const token = await signUp();
    const code = await newCode();
    for (let i = 0; i < 5; i++) expectFields(await post('/account/confirm-email', { code: wrong(code) }, token), 'code');
    expectFields(await post('/account/confirm-email', { code }, token), 'code');
    clock = at('10T08:01');
    await post('/account/email-code', {}, token);
    expect((await post('/account/confirm-email', { code: await newCode() }, token)).status).toBe(200);
  });

  test('many guesses at once are counted one by one', async () => {
    const token = await signUp();
    const code = await newCode();
    await Promise.all(Array.from({ length: 8 }, () => post('/account/confirm-email', { code: wrong(code) }, token)));
    const { rows } = await pool.query('SELECT wrong_tries FROM account_codes');
    expect(rows).toEqual([{ wrong_tries: 8 }]);
    expectFields(await post('/account/confirm-email', { code }, token), 'code');
  });

  test('a code works for one hour, and older ones next to newer ones', async () => {
    const token = await signUp();
    const first = await newCode();
    clock = at('10T08:30');
    await post('/account/email-code', {}, token);
    clock = at('10T09:00');
    expectFields(await post('/account/confirm-email', { code: first }, token), 'code');
    const second = await newCode();
    clock = at('10T09:10');
    await post('/account/email-code', {}, token);
    expect((await post('/account/confirm-email', { code: second }, token)).status).toBe(200);
    expect(await mails()).toEqual([]); // The third one is of no use any more.
  });

  test('at most one code a minute and five an hour', async () => {
    const token = await signUp();
    const ask = async (time: string) => {
      clock = at(time);
      const res = await post('/account/email-code', {}, token);
      return res.status === 204 ? 'sent' : [res.status, res.body.error.code, res.headers.get('retry-after')];
    };
    expect(await ask('10T08:00')).toEqual([429, 'RATE_LIMITED', '60']);
    for (const time of ['10T08:01', '10T08:02', '10T08:03', '10T08:04']) expect(await ask(time)).toBe('sent');
    expect(await ask('10T08:10')).toEqual([429, 'RATE_LIMITED', String(50 * 60)]);
    expect(await ask('10T09:00')).toBe('sent');
  });
});

describe('only confirmed addresses get emails about appointments', () => {
  let practice: Practice;
  beforeEach(async () => {
    practice = await newPractice({ timezone: UTC }, ['09:00-17:00']);
  });
  const asCustomer = (token: string): Api => (method, path, body) =>
    call(method, `/api${path}`, body, { Authorization: `Bearer ${token}` }, root);

  test('and the owner can see who gets none', async () => {
    const token = await signUp();
    const code = await newCode();
    const { id } = (await bookAt(asCustomer(token), practice, at('12T09:00'))).body.appointment;
    const move = (startsAt: string) =>
      practice.owner('PUT', `/business/appointments/${id}`, { staffId: null, startsAt }, root).then((res) => res.body.appointment);
    expect(await move(at('12T10:00'))).toMatchObject({ notice: null, person: { email: EMAIL, getsEmails: false } });
    clock = at('11T10:00');
    expect(await mails()).toEqual([]);

    clock = at('10T08:10');
    await post('/account/confirm-email', { code }, token);
    expect(await move(at('12T11:00'))).toMatchObject({ notice: 'waiting', person: { getsEmails: true } });
    clock = at('11T11:00');
    expect((await mails()).map((mail) => mail.kind).sort()).toEqual(['moved', 'reminder_24h']);
  });
});

describe('a forgotten password', () => {
  const forgot = (email = EMAIL) => post('/auth/forgot-password', { email });
  const reset = (code: string, change = {}) =>
    post('/auth/reset-password', { email: EMAIL, code, password: 'a new password', ...change });

  test('is replaced with a code, which logs out everywhere and confirms the email', async () => {
    const old = await signUp();
    expect(await forgot(' SARA@example.test')).toMatchObject({ status: 204, body: undefined });
    const code = codeIn((await mails()).find((mail) => mail.kind === 'reset_password'));
    const res = await reset(code);
    expect(res).toMatchObject({ status: 200, body: { user: { email: EMAIL, emailConfirmed: true } } });
    expect((await me(res.body.token)).status).toBe(200);
    expectError(await me(old), 401, 'SESSION_EXPIRED');
    expectError(await login(PASSWORD), 401, 'WRONG_LOGIN');
    expect((await me((await login('a new password')).body.token)).status).toBe(200);
    expectFields(await reset(code), 'code'); // Only once.
  });

  test('gives the same answers for an email without an account', async () => {
    const unknown = await forgot('nobody@example.test');
    expect([unknown.status, unknown.body]).toEqual([204, undefined]);
    expect(await mails()).toEqual([]);
    await signUp();
    await forgot();
    const code = await newCode();
    const answers = [await reset(wrong(code)), await reset(code, { email: 'nobody@example.test' })];
    for (const { body } of answers) body.error.requestId = '';
    expect(answers[0]!.body).toEqual(answers[1]!.body);
    expect(answers.map((res) => res.status)).toEqual([400, 400]);
    expect((await login(PASSWORD)).status).toBe(200);
  });

  test('too many requests are silent, and send nothing', async () => {
    await signUp();
    await mails();
    for (let i = 0; i < 3; i++) expect((await forgot()).status).toBe(204);
    expect(await mails()).toHaveLength(1);
  });

  test('five wrong tries end the code', async () => {
    await signUp();
    await forgot();
    const code = codeIn((await mails()).find((mail) => mail.kind === 'reset_password'));
    for (let i = 0; i < 5; i++) expectFields(await reset(wrong(code)), 'code');
    expectFields(await reset(code), 'code');
  });

  test('checks every field', async () => {
    expectFields(await post('/auth/forgot-password', { email: 'x' }), 'email');
    expectFields(await post('/auth/reset-password', {}), 'email', 'code', 'password');
    await signUp();
    await forgot();
    const code = codeIn((await mails()).find((mail) => mail.kind === 'reset_password'));
    expectFields(await reset(code, { password: 'short' }), 'password');
    expect((await reset(code)).status).toBe(200); // The mistake did not use it up.
  });
});

test('logging out everywhere ends every token, and only those of this person', async () => {
  const first = await signUp();
  const second = (await login(PASSWORD)).body.token;
  const lee = await signUp({ email: 'lee@example.test' });
  expect((await post('/account/log-out-everywhere', {}, first)).status).toBe(204);
  for (const token of [first, second]) expectError(await me(token), 401, 'SESSION_EXPIRED');
  expect((await me(lee)).status).toBe(200);
  expect((await me((await login(PASSWORD)).body.token)).status).toBe(200);
});

describe('deleting an account', () => {
  const remove = (token: string, body: unknown = { password: PASSWORD }) => post('/account/delete', body, token);
  const asUser = (token: string): Api => (method, path, body) =>
    call(method, `/api${path}`, body, { Authorization: `Bearer ${token}` }, root);
  const everything = async () => {
    const tables = ['users', 'businesses', 'staff', 'services', 'appointments', 'emails', 'account_codes', 'working_hours', 'time_off'];
    const all = await Promise.all(tables.map((table) => pool.query(`SELECT to_jsonb(t) AS row FROM ${table} t`)));
    return JSON.stringify(all.map(({ rows }) => rows));
  };

  test('needs the right password', async () => {
    const token = await signUp();
    for (const body of [{ password: 'wrong' }, { password: '' }, {}]) expectFields(await remove(token, body), 'password');
    expect((await me(token)).status).toBe(200);
  });

  test('erases the person, ends the login, and frees the email', async () => {
    const token = await signUp();
    expect((await remove(token)).status).toBe(204);
    expectError(await me(token), 401, 'LOGIN_REQUIRED');
    expectError(await login(PASSWORD), 401, 'WRONG_LOGIN');
    expect(await everything()).not.toMatch(/sara|evil|argon2/);
    expect(await mails()).toEqual([]);
    expect((await me(await signUp())).status).toBe(200);
    expect((await remove((await login(PASSWORD)).body.token)).status).toBe(204); // Two deleted ones are fine.
  });

  test('a customer: not while something is coming up; then the owner keeps the visit without the name', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-17:00']);
    const token = await signUp();
    const { id } = (await bookAt(asUser(token), practice, at('12T09:00'))).body.appointment;
    expectError(await remove(token), 409, 'HAS_APPOINTMENTS');
    expect((await me(token)).body.user.name).toBe(sara.name);
    clock = at('12T10:00'); // Just over.
    expect((await remove(token)).status).toBe(204);
    const show = () => practice.owner('GET', `/business/appointments/${id}`, undefined, root);
    expect((await show()).body.appointment.person).toEqual({
      name: 'Deleted customer', email: null, phone: null, isGuest: false, getsEmails: false,
    });
    // The owner can still move it, and nobody is told.
    const moved = await practice.owner('PUT', `/business/appointments/${id}`, { staffId: null, startsAt: at('13T10:00') }, root);
    expect(moved.body.appointment.notice).toBeNull();
    clock = at('12T10:01');
    expect(await mails()).toEqual([]);
    expect((await practice.owner('GET', '/business/stats?from=2027-01-13&to=2027-01-13', undefined, root)).body.bookings.total).toBe(1);
  });

  test('drops an email about a change that is still waiting', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-17:00']);
    const token = await signUp();
    await post('/account/confirm-email', { code: await newCode() }, token);
    const { id } = (await bookAt(asUser(token), practice, at('12T09:00'))).body.appointment;
    await practice.owner('POST', `/business/appointments/${id}/cancel`, undefined, root);
    expect((await remove(token)).status).toBe(204);
    expect(await mails()).toEqual([]);
  });

  test('an owner: the practice closes, guests are erased, and customers keep their history', async () => {
    const token = await signUp({ role: 'owner' });
    const owner = asUser(token);
    await owner('POST', '/business', { name: 'Smile', address: 'Street 1', timezone: UTC, currency: 'PKR' });
    const service = (await owner('POST', '/business/services', { name: 'Check-up', durationMin: 60, priceCents: 5000 })).body.service;
    const staff = (await owner('POST', '/business/staff', { name: 'Dr. Ali', serviceIds: [service.id] })).body.staffMember;
    const workingHours = [0, 1, 2, 3, 4, 5, 6].map((weekday) => ({ weekday, startTime: '09:00', endTime: '17:00' }));
    await owner('PUT', `/business/staff/${staff.id}/working-hours`, { workingHours });
    const { business } = (await owner('GET', '/business')).body;
    const practice = { service, sara: staff, id: business.id, currency: 'PKR' } as unknown as Practice;

    const customer = await newUser('customer');
    const visit = (await bookAt(customer, practice, at('12T09:00'), {}, root)).body.appointment;
    const guest = await owner('POST', '/business/appointments', {
      requestId: crypto.randomUUID(), serviceId: service.id, staffId: staff.id, startsAt: at('12T10:00'),
      priceCents: 5000, durationMin: 60, currency: 'PKR', guestName: 'Omar Guest', guestPhone: '0300 1234567',
    });
    expect(guest.status).toBe(201);
    clock = at('12T10:30');
    expectError(await remove(token), 409, 'HAS_APPOINTMENTS'); // The guest is still there.
    clock = at('12T11:00');
    expect((await remove(token)).status).toBe(204);

    expectError(await customer('GET', `/practices/${business.id}`, undefined, root), 404, 'PRACTICE_NOT_FOUND');
    expect((await customer('GET', '/practices', undefined, root)).body.practices).toEqual([]);
    const { past } = (await customer('GET', '/appointments', undefined, root)).body;
    expect(past).toMatchObject([{ id: visit.id, practice: { name: 'Smile' }, staff: { name: 'Dr. Ali' } }]);
    expect(await everything()).not.toMatch(/Omar|0300|sara@/);
    expect((await pool.query('SELECT 1 FROM working_hours')).rowCount).toBe(0);
  });

  test('a booking at the same moment cannot slip in', async () => {
    const practice = await newPractice({ timezone: UTC }, ['09:00-17:00']);
    const token = await signUp();
    const { rows } = await pool.query('SELECT id FROM users WHERE email = $1', [EMAIL]);
    const blocker = await pool.connect();
    try {
      await blocker.query('BEGIN');
      await blocker.query('SELECT 1 FROM users WHERE id = $1 FOR UPDATE', [rows[0].id]);
      const removed = remove(token);
      await waitingForLock(1);
      const booked = bookAt(asUser(token), practice, at('12T09:00'));
      await waitingForLock(2);
      await blocker.query('COMMIT');
      expect((await removed).status).toBe(204);
      expectError(await booked, 401, 'LOGIN_REQUIRED');
    } finally {
      blocker.release();
    }
    expect((await pool.query('SELECT 1 FROM appointments')).rowCount).toBe(0);
  });
});

test('every account path needs a login, and tries are limited', async () => {
  for (const path of ['email-code', 'confirm-email', 'log-out-everywhere', 'delete']) {
    expectError(await post(`/account/${path}`), 401, 'LOGIN_REQUIRED');
  }
  const limited = await startApp({ authRateLimit: 1 });
  for (const path of ['/auth/forgot-password', '/auth/reset-password', '/account/delete']) {
    const attempt = () => call('POST', `/api${path}`, {}, {}, limited);
    expect((await attempt()).status).toBeLessThan(429);
    expect((await attempt()).body).toEqual(errorBody('RATE_LIMITED'));
  }
});
