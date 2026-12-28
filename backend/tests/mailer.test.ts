import { mkdtempSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { createServer, type AddressInfo, type Socket } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, expect, test } from 'vitest';
import { createMailer, type Mail } from '../src/mailer.js';
import { closedPortUrl } from './brokenDatabases.js';

const mail: Mail = {
  id: 'one',
  kind: 'moved',
  to: { name: 'Sara\r\nBcc: evil@example.test', address: 'sara@example.test' },
  subject: 'Smile\r\nBcc: evil@example.test',
  text: 'Hello Zoë,\n.\nBye',
};
const from = 'BookEasy <hello@example.com>';
const cleanUps: (() => void)[] = [];
afterEach(() => cleanUps.splice(0).forEach((cleanUp) => cleanUp()));

/** A tiny mail server. `answers` replaces its answer to a command; null hangs up instead. */
async function mailServer(answers: Record<string, string | null> = {}) {
  const received: string[] = [];
  const recipients: string[] = [];
  const sockets = new Set<Socket>();
  const server = createServer((socket) => {
    sockets.add(socket);
    socket.on('error', () => {});
    let text = '';
    let isMessage = false;
    const answer = (command: string, normal: string) => {
      const line = command in answers ? answers[command] : normal;
      if (line === null) socket.destroy();
      else socket.write(`${line}\r\n`);
      return line === normal;
    };
    answer('GREETING', '220 test');
    socket.on('data', (data) => {
      text += data;
      for (;;) {
        const end = isMessage ? text.indexOf('\r\n.\r\n') : text.indexOf('\r\n');
        if (end < 0) return;
        const part = text.slice(0, end);
        text = text.slice(end + (isMessage ? 5 : 2));
        if (isMessage) {
          isMessage = false;
          received.push(part);
          answer('MESSAGE', '250 taken');
          continue;
        }
        const command = part.split(/[ :]/)[0]!.toUpperCase();
        if (command === 'RCPT') recipients.push(part);
        if (command === 'DATA') isMessage = answer('DATA', '354 go on');
        else answer(command, '250 ok');
      }
    });
  });
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  cleanUps.push(() => {
    for (const socket of sockets) socket.destroy();
    server.close();
  });
  const send = createMailer({ smtpUrl: `smtp://127.0.0.1:${(server.address() as AddressInfo).port}`, from, folder: '' });
  return { send, received, recipients };
}

test('hands over a correct email to one address only', async () => {
  const { send, received, recipients } = await mailServer();
  expect(await send(mail)).toEqual({ result: 'sent' });
  expect(recipients).toEqual(['RCPT TO:<sara@example.test>']);
  expect(received).toHaveLength(1);
  const [head, body] = received[0]!.split(/\r\n\r\n/) as [string, string];
  expect(head).toMatch(/^From: BookEasy <hello@example\.com>$/m);
  expect(head).toMatch(/^Message-ID: <one@example\.com>$/im);
  expect(head).toMatch(/^Auto-Submitted: auto-generated$/im);
  expect(head).not.toMatch(/^Bcc:/im);
  expect(body.length).toBeGreaterThan(10);
});

test.each<[string, Record<string, string | null>, string]>([
  ['hangs up at once', { GREETING: null }, 'later'],
  ['is too busy', { GREETING: '421 busy' }, 'later'],
  ['refuses our own address', { MAIL: '550 no' }, 'later'],
  ['does not know the address', { RCPT: '550 no sara@example.test' }, 'refused'],
  ['wants us to come back', { RCPT: '450 wait' }, 'later'],
  ['hangs up when the email begins', { DATA: null }, 'unsure'], // Careful rather than right.
  ['does not want the text', { MESSAGE: '554 spam' }, 'refused'],
  ['cannot save the text now', { MESSAGE: '451 full' }, 'later'],
  ['hangs up after the text', { MESSAGE: null }, 'unsure'],
])('a mail server that %s', async (_name, answers, result) => {
  const { send } = await mailServer(answers);
  const outcome = await send(mail);
  expect(outcome).toEqual({ result, cause: expect.stringMatching(/./) });
  expect(JSON.stringify(outcome)).not.toContain('sara');
});

test('a mail server that is off', async () => {
  const { port } = new URL(await closedPortUrl());
  const send = createMailer({ smtpUrl: `smtp://127.0.0.1:${port}`, from, folder: '' });
  expect(await send(mail)).toMatchObject({ result: 'later' });
});

test('without a mail server, each email becomes a private file', async () => {
  const folder = join(mkdtempSync(join(tmpdir(), 'bookeasy-mail-')), 'new');
  const send = createMailer({ smtpUrl: null, from, folder });
  expect(await send({ ...mail, text: 'Hello Sara' })).toEqual({ result: 'sent' });
  const [name, ...more] = readdirSync(folder);
  expect(more).toEqual([]);
  expect(name).toMatch(/ moved one\.eml$/);
  expect(readFileSync(join(folder, name!), 'utf8')).toMatch(/Hello Sara/);
  expect(statSync(join(folder, name!)).mode & 0o077).toBe(0);
});
