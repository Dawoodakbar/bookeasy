import { afterAll, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { createPool } from '../src/database.js';
import { startEmailJob } from '../src/emailJob.js';
import { queueReminders, sendNextEmail } from '../src/emails.js';
import type { Mail, Outcome } from '../src/mailer.js';
import {
  addStaff, book as bookAt, everyDay, newPractice, newUser, pool, SECRET, setHours, startApp, startDefaultApp, stopApps, UTC,
  type Api, type Practice,
} from './testApp.js';
import { testDatabaseUrl } from './testDatabase.js';

/** A time in January 2027; the 12th is a Tuesday. */
const at = (text: string) => `2027-01-${text}:00Z`;

const appPool = createPool(testDatabaseUrl());
let root: string;
let clock: string;
let practice: Practice;
let owner: Api;
let customer: Api;
let sent: Mail[];
let logs: string[];
let outcome: Outcome | (() => Outcome | Promise<Outcome>);

const now = () => new Date(clock);
const log = (line: string) => void logs.push(line);
const send = async (mail: Mail) => {
  sent.push(mail);
  return typeof outcome === 'function' ? outcome() : outcome;
};
const withClock = (api: Api): Api => (method, path, body) => api(method, path, body, root);

/** What the job does each time. Returns the new emails. */
async function work(time = clock) {
  clock = time;
  const before = sent.length;
  await queueReminders(appPool, now());
  while (await sendNextEmail({ pool: appPool, send, secret: SECRET, now, log }));
  return sent.slice(before);
}
const kinds = async (time?: string) => (await work(time)).map((mail) => mail.kind);

async function book(startsAt: string, api = customer): Promise<string> {
  const res = await bookAt(api, practice, startsAt, {}, root);
  expect(res.status, JSON.stringify(res.body)).toBe(201);
  return res.body.appointment.id;
}
const ok = async (res: ReturnType<Api>) => {
  const { status, body } = await res;
  expect(status, JSON.stringify(body)).toBe(200);
  return body.appointment;
};
const move = (id: string, startsAt: string, staffId = practice.sara.id, api = owner) =>
  ok(api('PUT', `${api === owner ? '/business' : ''}/appointments/${id}`, { staffId, startsAt }));
const cancel = (id: string, api = owner) => ok(api('POST', `${api === owner ? '/business' : ''}/appointments/${id}/cancel`));
const notice = async (id: string) => (await ok(owner('GET', `/business/appointments/${id}`))).notice;
const statuses = async () => (await pool.query('SELECT status FROM emails ORDER BY created_at, id')).rows.map((row) => row.status);

beforeAll(async () => {
  await startDefaultApp();
  root = await startApp({ now });
});
beforeEach(async () => {
  clock = at('10T08:00');
  sent = [];
  logs = [];
  outcome = { result: 'sent' };
  await pool.query('TRUNCATE users CASCADE');
  practice = await newPractice({ timezone: UTC }, ['09:00-17:00']);
  owner = withClock(practice.owner);
  customer = withClock(await newUser('customer'));
});
afterAll(async () => {
  await appPool.end();
  await stopApps();
});

describe('reminders', () => {
  test('go out 24 hours and 2 hours before, once each', async () => {
    await book(at('12T09:00'));
    expect(await kinds(at('11T08:59'))).toEqual([]);
    expect(await kinds(at('11T09:00'))).toEqual(['reminder_24h']);
    expect(await kinds(at('11T09:01'))).toEqual([]);
    expect(await kinds(at('12T06:59'))).toEqual([]);
    expect(await kinds(at('12T07:00'))).toEqual(['reminder_2h']);
    expect(await kinds(at('12T08:00'))).toEqual([]);
  });

  test("say what is needed, on the practice's clock, without the service", async () => {
    practice = await newPractice({ timezone: 'America/New_York', address: '1 Main St\r\nFloor 2' }, ['09:00-17:00']);
    await book(at('12T14:00'));
    const [mail] = await work(at('11T14:00'));
    expect(mail!.to).toEqual({ name: 'Test', address: expect.stringMatching(/@example\.test$/) });
    expect(mail!.subject).toBe('Reminder: Smile Dental, Tue 12 January 2027, 9:00 AM');
    expect(mail!.text).toContain(
      'When: Tue 12 January 2027, 9:00 AM (New York time)\nWith: Dr. Sara\nWhere: Smile Dental, 1 Main St, Floor 2\n',
    );
    expect(mail!.subject + mail!.text).not.toContain('Check-up');
  });

  test('are not sent for a time that was chosen too shortly before', async () => {
    clock = at('11T09:30');
    await book(at('12T09:00'));
    expect(await kinds()).toEqual([]);
    expect(await kinds(at('12T07:00'))).toEqual(['reminder_2h']);
    clock = at('12T12:30');
    await book(at('12T14:00'));
    expect(await kinds()).toEqual([]);
  });

  test('never go out after cancelling, also when they were waiting already', async () => {
    const id = await book(at('12T09:00'));
    await cancel(await book(at('12T11:00')), customer);
    await queueReminders(appPool, new Date(at('11T09:00')));
    clock = at('11T08:59');
    await cancel(id, customer);
    expect(await kinds(at('11T09:00'))).toEqual([]);
    expect(await kinds(at('12T07:00'))).toEqual([]);
  });

  test('follow the appointment when it moves', async () => {
    const id = await book(at('12T09:00'));
    expect(await kinds(at('11T08:00'))).toEqual([]);
    await move(id, at('14T09:00'), undefined, customer);
    expect(await kinds(at('11T09:00'))).toEqual([]);
    expect(await kinds(at('13T09:00'))).toEqual(['reminder_24h']);
  });

  test('come back when it moves away and back, but never twice for one time', async () => {
    const id = await book(at('14T09:00'));
    await queueReminders(appPool, new Date(at('13T09:00')));
    await move(id, at('15T09:00'), undefined, customer);
    await work(at('13T08:00')); // Throws the outdated one away.
    clock = at('12T09:00');
    await move(id, at('14T09:00'), undefined, customer);
    expect(await kinds(at('13T09:00'))).toEqual(['reminder_24h']);
    await move(id, at('15T09:00'));
    await move(id, at('14T09:00'));
    expect(await kinds(at('13T09:05'))).toEqual([]);
  });

  test('are only for customers, and not for visits that are marked', async () => {
    const { service, sara, currency } = practice;
    const body = {
      requestId: crypto.randomUUID(), serviceId: service.id, staffId: sara.id, startsAt: at('12T09:00'),
      priceCents: service.priceCents, durationMin: service.durationMin, currency, guestName: 'Ali', guestPhone: null,
    };
    expect((await owner('POST', '/business/appointments', body)).status).toBe(201);
    expect(await kinds(at('11T09:00'))).toEqual([]);
  });

  test('still go out after a break, but not when they are useless', async () => {
    await book(at('12T09:00'));
    expect(await kinds(at('11T20:59'))).toEqual(['reminder_24h']);
    await book(at('14T09:00'));
    expect(await kinds(at('13T21:00'))).toEqual([]);
    expect(await kinds(at('14T07:59'))).toEqual(['reminder_2h']);
  });

  test('several servers together send each one once', async () => {
    for (const hour of ['09', '10', '11', '12', '13', '14']) await book(at(`12T${hour}:00`));
    clock = at('11T14:00');
    await Promise.all(Array.from({ length: 5 }, () => work()));
    expect(sent).toHaveLength(6);
    expect(new Set(sent.map((mail) => mail.id)).size).toBe(6);
  });
});

describe('when the owner changes something', () => {
  test('a move is told once, with the time before', async () => {
    const id = await book(at('12T09:00'));
    expect(await notice(id)).toBeNull();
    expect((await move(id, at('13T10:00'))).notice).toBe('waiting');
    await move(id, at('13T10:00')); // The same again.
    const [mail, ...more] = await work();
    expect(more).toEqual([]);
    expect(mail!.subject).toBe('Your appointment at Smile Dental was moved to Wed 13 January 2027, 10:00 AM');
    expect(mail!.text).toContain('Before, it was Tue 12 January 2027, 9:00 AM (Abidjan time) with Dr. Sara.');
    expect(await notice(id)).toBe('sent');
  });

  test('two quick moves give one email, from what the customer knew', async () => {
    const id = await book(at('12T09:00'));
    await move(id, at('13T10:00'));
    await move(id, at('14T11:00'));
    const [mail, ...more] = await work();
    expect(more).toEqual([]);
    expect(mail!.text).toContain('When: Thu 14 January 2027, 11:00 AM');
    expect(mail!.text).toContain('Before, it was Tue 12 January 2027, 9:00 AM');
  });

  test('moving back before the email went out tells nothing', async () => {
    const id = await book(at('12T09:00'));
    await move(id, at('13T10:00'));
    expect((await move(id, at('12T09:00'))).notice).toBeNull();
    expect(await work()).toEqual([]);
  });

  test('another staff member at the same time is told too', async () => {
    const ali = await addStaff(practice.owner, [practice.service.id], 'Dr. Ali');
    await setHours(practice.owner, ali.id, everyDay('09:00-17:00'));
    await move(await book(at('12T09:00')), at('12T09:00'), ali.id);
    const [mail] = await work();
    expect(mail!.text).toContain('With: Dr. Ali');
    expect(mail!.text).toContain('with Dr. Sara.');
  });

  test('a cancellation is told once, for the time the customer knew', async () => {
    const id = await book(at('12T09:00'));
    await move(id, at('13T10:00'));
    expect((await cancel(id)).notice).toBe('waiting');
    await cancel(id);
    const [mail, ...more] = await work();
    expect(more).toEqual([]);
    expect(mail!.subject).toBe('Your appointment at Smile Dental on Tue 12 January 2027, 9:00 AM was cancelled');
  });

  test("the customer's own changes, and a visit that has begun, are not told", async () => {
    const id = await book(at('12T09:00'));
    await move(id, at('13T10:00'), undefined, customer);
    await cancel(id, customer);
    const late = await book(at('10T09:00'));
    clock = at('10T09:00');
    expect((await cancel(late)).notice).toBeNull();
    expect(await work()).toEqual([]);
  });

  test('a move that the customer changed since is outdated', async () => {
    const id = await book(at('12T09:00'));
    await move(id, at('13T10:00'));
    await move(id, at('14T10:00'), undefined, customer);
    expect(await work()).toEqual([]);
    await move(id, at('15T10:00'));
    expect((await work())[0]!.text).toContain('Before, it was Thu 14 January 2027, 10:00 AM');
  });

  test('a change that is not saved tells nothing', async () => {
    const id = await book(at('12T09:00'));
    await book(at('13T10:00'), withClock(await newUser('customer')));
    expect((await owner('PUT', `/business/appointments/${id}`, { staffId: null, startsAt: at('13T10:00') })).status).toBe(409);
    expect(await work()).toEqual([]);
  });
});

describe('trouble', () => {
  const later: Outcome = { result: 'later', cause: 'ECONNREFUSED CONN' };

  test('tries again later, with longer and longer waits', async () => {
    const id = await book(at('12T09:00'));
    await cancel(id);
    outcome = later;
    expect(await work(at('10T09:00'))).toHaveLength(1);
    expect(await work()).toHaveLength(0);
    expect(await work(at('10T09:01'))).toHaveLength(1);
    expect(await work(at('10T09:02'))).toHaveLength(0);
    expect(await notice(id)).toBe('waiting');
    outcome = { result: 'sent' };
    expect(await work(at('10T09:03'))).toHaveLength(1);
    expect(await notice(id)).toBe('sent');
    expect(new Set(sent.map((mail) => mail.id)).size).toBe(1);
  });

  test('a mail server that is off is asked once, not once for every email', async () => {
    for (const hour of ['09', '10', '11']) await cancel(await book(at(`12T${hour}:00`)));
    outcome = later;
    expect(await work()).toHaveLength(1);
    outcome = { result: 'sent' };
    expect(await work(at('10T09:00'))).toHaveLength(3);
  });

  test('a refused address does not hold up the others, and the owner can see it', async () => {
    const ids = [await book(at('12T09:00')), await book(at('12T10:00'))];
    for (const id of ids) await cancel(id);
    outcome = () => (sent.length === 1 ? { result: 'refused', cause: 'EENVELOPE RCPT TO 550' } : { result: 'sent' });
    expect(await work()).toHaveLength(2);
    expect((await Promise.all(ids.map(notice))).sort()).toEqual(['failed', 'sent']);
    expect(await work(at('11T09:00'))).toHaveLength(0);
    expect(logs.join()).toContain('RCPT TO 550');
    expect(logs.join()).not.toContain('@');
  });

  test('when nobody knows: never a second reminder, but do repeat a change', async () => {
    await book(at('12T09:00'));
    const id = await book(at('14T09:00'));
    outcome = { result: 'unsure', cause: 'ECONNECTION CONN' };
    expect(await kinds(at('11T09:00'))).toEqual(['reminder_24h']);
    expect(await kinds(at('11T12:00'))).toEqual([]);
    await cancel(id);
    expect(await kinds()).toEqual(['cancelled']);
    expect(await kinds(at('11T12:01'))).toEqual(['cancelled']);
  });

  test('the same after a crash in the middle of sending', async () => {
    await book(at('12T09:00'));
    const id = await book(at('14T09:00'));
    outcome = () => {
      throw new Error('crash');
    };
    await expect(work(at('11T09:00'))).rejects.toThrow('crash');
    await cancel(id);
    await expect(work(at('11T09:01'))).rejects.toThrow('crash');
    outcome = { result: 'sent' };
    expect(await kinds(at('11T09:09'))).toEqual([]);
    expect(await kinds(at('11T09:11'))).toEqual(['cancelled']);
    expect((await statuses()).sort()).toEqual(['failed', 'sent']);
  });

  test('gives up when it is too late to be useful', async () => {
    await book(at('12T09:00'));
    outcome = later;
    await work(at('12T07:00'));
    outcome = { result: 'sent' };
    expect(await work(at('12T08:00'))).toEqual([]);
    expect(await statuses()).toEqual(['failed']);
  });
});

describe('the job', () => {
  test('sends by itself, and stopping waits for the email that is being sent', async () => {
    const ids = [await book(at('12T09:00')), await book(at('12T10:00'))];
    let finish = () => {};
    outcome = () => new Promise((resolve) => (finish = () => resolve({ result: 'sent' })));
    const stop = startEmailJob({ pool: appPool, send, secret: SECRET, log, now, everyMs: 10 });
    for (const id of ids) await cancel(id);
    await vi.waitFor(() => expect(sent).toHaveLength(1));
    let hasStopped = false;
    const stopped = stop().then(() => (hasStopped = true));
    await new Promise((resolve) => setTimeout(resolve, 50));
    expect(hasStopped).toBe(false);
    finish();
    await stopped;
    expect((await statuses()).sort()).toEqual(['sent', 'waiting']);
  });

  test('goes on after a problem, and logs it once', async () => {
    await cancel(await book(at('12T09:00')));
    let runs = 0;
    const clockThatFails = () => {
      if (++runs < 4) throw new Error('secret');
      return now();
    };
    const stop = startEmailJob({ pool: appPool, send, secret: SECRET, log, now: clockThatFails, everyMs: 5 });
    await vi.waitFor(() => expect(sent).toHaveLength(1));
    await stop();
    expect(logs).toHaveLength(1);
    expect(logs[0]).toContain('emailJobFailed');
    expect(logs[0]).not.toContain('secret');
  });
});
