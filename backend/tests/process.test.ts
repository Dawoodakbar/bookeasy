import { spawn, type ChildProcess } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { createServer, type AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { afterAll, afterEach, beforeAll, expect, test } from 'vitest';
import { loadEnvFile } from '../src/config.js';
import { migrate } from '../src/migrations.js';
import { closedPortUrl, databaseBehindCable, fakeDatabase } from './brokenDatabases.js';
import { stopApps, waitingForLock, whileLocked } from './testApp.js';
import { dropDatabase, recreateDatabase, testDatabaseUrl } from './testDatabase.js';

const ROOT = join(import.meta.dirname, '..');
const EMPTY = 'bookeasy_empty_test';
beforeAll(() => recreateDatabase(EMPTY));
afterAll(async () => {
  await dropDatabase(EMPTY);
  await stopApps();
});

const children: ChildProcess[] = [];
afterEach(() => {
  for (const child of children.splice(0)) child.kill('SIGKILL'); // A failed test may leave one running.
});

const freePort = () =>
  new Promise<number>((resolve) => {
    const server = createServer().listen(0, '127.0.0.1', () => {
      const { port } = server.address() as AddressInfo;
      server.close(() => resolve(port));
    });
  });

/** Runs the real program. Always sets DATABASE_URL, so backend/.env cannot point it at real data. */
async function run(env: Record<string, string> = {}, { file = 'src/server.ts', preload = '' } = {}) {
  const port = env.PORT ?? String(await freePort());
  // A file, not a data: address, because an address would put the code itself into the stack trace.
  const preloadFile = join(mkdtempSync(join(tmpdir(), 'bookeasy-preload-')), 'preload.mjs');
  writeFileSync(preloadFile, preload);
  const preloads = preload ? ['--import', pathToFileURL(preloadFile).href] : [];
  const child = spawn(process.execPath, ['--import', 'tsx', ...preloads, file], {
    cwd: ROOT,
    env: { ...process.env, DATABASE_URL: testDatabaseUrl(), JWT_SECRET: 'x'.repeat(40), PORT: port, MAIL_FOLDER: tmpdir(), ...env },
  });
  children.push(child);
  let output = '';
  child.stdout.on('data', (data) => (output += data));
  child.stderr.on('data', (data) => (output += data));
  const exit = new Promise<number | null>((resolve) => child.on('close', resolve));
  return {
    child,
    exit,
    output: () => output,
    url: `http://127.0.0.1:${port}/api`,
    running: () => expect.poll(() => output, { timeout: 8000 }).toContain('BookEasy API running'),
  };
}

test('a used port, bad settings and a missing migration each give one clear line and exit code 1', async () => {
  const busy = createServer().listen(0, '127.0.0.1');
  await new Promise((resolve) => busy.once('listening', resolve));
  const usedPort = String((busy.address() as AddressInfo).port);
  const refused = await fakeDatabase('28P01');
  const cases: [Record<string, string>, string][] = [
    [{ PORT: usedPort }, `port ${usedPort} is already used by another program`],
    [{ JWT_SECRET: '' }, 'JWT_SECRET is missing'],
    [{ DATABASE_URL: '' }, 'is missing'], // The setting, or the whole file on a computer without one.
    [{ DATABASE_URL: 'mysql://root:hunter2@x/y' }, 'DATABASE_URL is not a postgres:// address'],
    [{ HOST: '192.0.2.1' }, 'HOST is not an address of this computer'],
    [{ HOST: 'no-such-host.invalid' }, 'HOST is not an address of this computer'],
    [{ PORT: 'abc' }, 'PORT must be a whole number'],
    [{ DATABASE_URL: testDatabaseUrl(EMPTY) }, 'the database is missing 001_init.sql, 002_business_setup.sql'],
    [{ DATABASE_URL: testDatabaseUrl('bookeasy_nowhere_test') }, 'does not exist'],
    [{ DATABASE_URL: refused.url }, 'refused the login'],
  ];
  await Promise.all(
    cases.map(async ([env, message]) => {
      const server = await run(env);
      expect(await server.exit, message).toBe(1);
      expect(server.output().trim().split('\n'), message).toHaveLength(1);
      expect(server.output()).toMatch(/^Could not start: /);
      expect(server.output()).toContain(message);
      expect(server.output()).not.toMatch(/hunter2|sara/);
    }),
  );
  busy.close();
  refused.close();
}, 30_000);

test('a missing or unreadable .env file', () => {
  const dir = mkdtempSync(join(tmpdir(), 'bookeasy-env-'));
  const before = process.env.DATABASE_URL;
  delete process.env.DATABASE_URL;
  try {
    expect(() => loadEnvFile(join(dir, 'missing'))).toThrow('backend/.env is missing');
    expect(() => loadEnvFile(dir)).toThrow('could not be read');
    process.env.DATABASE_URL = 'postgres://x/y';
    expect(() => loadEnvFile(join(dir, 'missing'))).not.toThrow(); // A hosted server sets them itself.
    writeFileSync(join(dir, 'env'), 'DATABASE_URL=postgres://other/z\nBOOKEASY_TEST_ONLY=1');
    loadEnvFile(join(dir, 'env'));
    expect(process.env.BOOKEASY_TEST_ONLY).toBe('1');
    expect(process.env.DATABASE_URL).toBe('postgres://x/y');
  } finally {
    delete process.env.BOOKEASY_TEST_ONLY;
    if (before === undefined) delete process.env.DATABASE_URL;
    else process.env.DATABASE_URL = before;
  }
});

test('starts while the database is off, and works when it comes on', async () => {
  const cable = await databaseBehindCable();
  cable.cut();
  const server = await run({ DATABASE_URL: cable.url });
  await server.running();
  expect(server.output()).toContain('databaseUnavailableAtStart');
  expect((await fetch(`${server.url}/health`)).status).toBe(503);
  await cable.repair();
  expect((await fetch(`${server.url}/health`)).status).toBe(200);
  server.child.kill('SIGTERM');
  expect(await server.exit).toBe(0);
  cable.cut();
}, 20_000);

test.each([
  ['uncaughtException', "throw new Error('secret sara')"],
  ['unhandledRejection', "Promise.reject(new Error('secret sara'))"],
])('%s is logged without its message, and ends the process', async (event, code) => {
  const server = await run({}, { preload: `process.on('SIGUSR2', () => { ${code} })` });
  await server.running();
  server.child.kill('SIGUSR2');
  expect(await server.exit).toBe(1);
  const line = server.output().split('\n').find((text) => text.includes(event));
  expect(JSON.parse(line!)).toMatchObject({ event, cause: expect.stringMatching(/^Error/) });
  expect(server.output()).not.toMatch(/secret|sara/);
}, 20_000);

test('SIGTERM lets a running request finish', async () => {
  const server = await run();
  await server.running();
  let running: Promise<Response> | undefined;
  // Login only reads, so only this strongest lock makes it wait.
  await whileLocked({ tables: 'users', mode: 'ACCESS EXCLUSIVE' }, async () => {
    const request = fetch(`${server.url}/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{"email":"a@example.test","password":"x"}',
    });
    await waitingForLock(1);
    server.child.kill('SIGTERM');
    // It is stopping once it takes no new connections.
    const reachable = () => fetch(`${server.url}/health`).then(() => true, () => false);
    await expect.poll(reachable, { interval: 10 }).toBe(false);
    running = request;
  });
  const res = await running!;
  expect([res.status, res.headers.get('connection')]).toEqual([401, 'close']);
  expect(await server.exit).toBe(0);
}, 20_000);

test('the migration command: clear message, and it needs only DATABASE_URL', async () => {
  const off = await run({ DATABASE_URL: await closedPortUrl() }, { file: 'src/migrate.ts' });
  expect(await off.exit).toBe(1);
  expect(off.output().trim()).toBe('Could not migrate: the database cannot be reached. Start it with "scripts/db.sh start".');
  await migrate(testDatabaseUrl(EMPTY));
  const again = await run({ DATABASE_URL: testDatabaseUrl(EMPTY), JWT_SECRET: '' }, { file: 'src/migrate.ts' });
  expect(await again.exit).toBe(0);
  expect(again.output()).toContain('already up to date');
}, 20_000);
