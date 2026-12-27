import { connect } from 'node:net';
import { afterAll, beforeEach, expect, test } from 'vitest';
import { describeListenProblem } from '../src/startProblem.js';
import { call, expectError, logs, newUser, startServer, stopApps, waitingForLock, whileLocked } from './testApp.js';

beforeEach(() => {
  logs.length = 0;
});
afterAll(stopApps);

const HEAD = 'POST /api/auth/login HTTP/1.1\r\nHost: x\r\nContent-Type: application/json\r\n';
const logged = () => logs.map((line) => JSON.parse(line));

/** Sends exactly this text, and collects what comes back. */
function send(port: number, text: string) {
  const socket = connect(port, '127.0.0.1');
  let received = '';
  socket.on('data', (data) => (received += data));
  socket.on('error', () => {});
  socket.write(text);
  return { socket, received: () => received, closed: new Promise((resolve) => socket.once('close', resolve)) };
}

test('a client that disconnects halfway is not reported as a database problem', async () => {
  const { port, server } = await startServer();
  const arrived = new Promise((resolve) => server.once('request', resolve));
  const { socket } = send(port, `${HEAD}Content-Length: 100\r\n\r\n{"email":`);
  await arrived;
  socket.destroy();
  await expect.poll(logged).toHaveLength(1);
  expect(logged()[0]).toMatchObject({ status: 400, code: 'INVALID_JSON' });
});

test('a very large upload is refused at once, without waiting for it', async () => {
  const { port } = await startServer();
  const { socket, received } = send(port, `${HEAD}Content-Length: 10000000000\r\n\r\n{`);
  await expect.poll(received).toContain('BODY_TOO_LARGE');
  expect(received()).toMatch(/^HTTP\/1\.1 413 /);
  socket.destroy();
});

test.each([
  ['with a slow body', `${HEAD}Content-Length: 100\r\n\r\n{"email":`, 1],
  ['that is too large and has no known size', `${HEAD}Transfer-Encoding: chunked\r\n\r\n5000\r\n${'a'.repeat(0x5000)}\r\n`, 1],
  ['with slow headers', 'POST /api/auth/login HTTP/1.1\r\nHost:', 0],
])('an upload %s is ended, without blaming the database', async (_name, text, lines) => {
  const { port } = await startServer({}, 200);
  const { received, closed } = send(port, text);
  await closed;
  expect(received()).toMatch(/^HTTP\/1\.1 (408|413) /);
  expect(logged()).toHaveLength(lines);
  for (const line of logged()) expect(line.status).toBeLessThan(500);
});

test('stopping ends after its limit, even when a request hangs', async () => {
  const api = await newUser('customer');
  const { url, stop } = await startServer();
  await whileLocked({ tables: 'users', mode: 'ACCESS EXCLUSIVE' }, async () => {
    const hanging = api('GET', '/me', undefined, url);
    await waitingForLock(1);
    let cleaned = false;
    const start = Date.now();
    await stop(100, async () => (cleaned = true));
    expect(Date.now() - start).toBeLessThan(1000);
    expect(cleaned).toBe(false);
    void hanging.catch(() => {});
  });
});

test('stopping does not wait for clients that keep their connection open', async () => {
  const { url, stop } = await startServer();
  expectError(await call('GET', '/api/me', undefined, {}, url), 401, 'LOGIN_REQUIRED');
  let cleaned = false;
  const start = Date.now();
  await stop(3000, async () => (cleaned = true));
  expect(cleaned).toBe(true);
  expect(Date.now() - start).toBeLessThan(1000);
});

test('an error after the server has started is logged', async () => {
  const { server } = await startServer();
  for (let i = 0; i < 2; i++) server.emit('error', Object.assign(new Error('sara'), { code: 'EMFILE' }));
  expect(logged()).toMatchObject([{ event: 'serverError' }, { event: 'serverError' }]);
  expect(logs.join()).toContain('EMFILE');
  expect(logs.join()).not.toContain('sara');
});

test('a port that this account may not use', () => {
  const err = Object.assign(new Error('x'), { code: 'EACCES' });
  expect(describeListenProblem(err, 80)).toContain('may not use port 80');
});
