import argon2 from 'argon2';
import jwt from 'jsonwebtoken';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { base, call, errorBody, pool, SECRET, startApp, startDefaultApp, stopApps } from './testApp.js';
import { testDatabaseUrl } from './testDatabase.js';

const ORIGIN = 'http://localhost:51234';
const sara = { name: 'Sara', email: 'sara@example.test', password: 'correct horse', role: 'customer' };

const signup = (body: unknown) => call('POST', '/api/auth/signup', body);
const login = (body: unknown) => call('POST', '/api/auth/login', body);
const me = (authorization?: string) =>
  call('GET', '/api/me', undefined, authorization === undefined ? {} : { Authorization: authorization });

/** A valid address of exactly this many characters. */
const emailOfLength = (length: number) => `${'a'.repeat(length - '@example.test'.length)}@example.test`;

beforeAll(startDefaultApp);
beforeEach(() => pool.query('TRUNCATE users CASCADE'));
afterEach(() => vi.restoreAllMocks());
afterAll(async () => {
  await stopApps();
});

describe('POST /api/auth/signup', () => {
  test.each(['customer', 'owner'])('creates a %s', async (role) => {
    const res = await signup({ ...sara, role });
    expect(res.status).toBe(201);
    expect(res.body).toEqual({
      token: expect.any(String),
      user: { id: expect.stringMatching(/^[0-9a-f-]{36}$/), name: 'Sara', email: sara.email, role },
    });
  });

  test('stores an Argon2 hash, not the password', async () => {
    await signup(sara);
    const { rows } = await pool.query('SELECT password_hash FROM users');
    expect(rows[0].password_hash).toMatch(/^\$argon2id\$/);
  });

  test('tidies name and email, and ignores extra fields', async () => {
    const res = await signup({ ...sara, name: '  Sara ', email: ' SARA@Example.test ', id: 'x' });
    expect(res.body.user).toMatchObject({ name: 'Sara', email: 'sara@example.test' });
    expect(res.body.user.id).not.toBe('x');
  });

  test.each([
    ['no name', { name: undefined }],
    ['blank name', { name: '   ' }],
    ['very long name', { name: 'a'.repeat(101) }],
    ['zero byte in name', { name: 'a\u0000b' }],
    ['no email', { email: undefined }],
    ['bad email', { email: 'nope' }],
    ['255-character email', { email: emailOfLength(255) }],
    ['email that is not text', { email: { a: 1 } }],
    ['no password', { password: undefined }],
    ['7-character password', { password: '1234567' }],
    ['very long password', { password: 'a'.repeat(257) }],
    ['no role', { role: undefined }],
    ['unknown role', { role: 'admin' }],
  ])('rejects %s', async (_name, change) => {
    const res = await signup({ ...sara, ...change });
    expect(res.status).toBe(400);
    expect(res.body).toEqual(errorBody('INVALID_INPUT'));
    expect((await pool.query('SELECT 1 FROM users')).rowCount).toBe(0);
  });

  test('accepts an 8-character password', async () => {
    expect((await signup({ ...sara, password: '12345678' })).status).toBe(201);
  });

  test.each([
    ['100-character name', { name: 'a'.repeat(100) }],
    ['254-character email', { email: emailOfLength(254) }],
    ['256-character password', { password: 'a'.repeat(256) }],
  ])('accepts a %s', async (_name, change) => {
    expect((await signup({ ...sara, ...change })).status).toBe(201);
  });

  test('rejects an email that is taken, in any letter case', async () => {
    await signup(sara);
    const res = await signup({ ...sara, email: 'Sara@Example.TEST' });
    expect(res.status).toBe(409);
    expect(res.body).toEqual(errorBody('EMAIL_TAKEN'));
  });

  test('two sign ups at the same moment: one 201 and one 409', async () => {
    const results = await Promise.all([signup(sara), signup({ ...sara, email: 'SARA@example.test' })]);
    expect(results.map((r) => r.status).sort()).toEqual([201, 409]);
    expect(results.find((r) => r.status === 409)!.body).toEqual(errorBody('EMAIL_TAKEN'));
    expect((await pool.query('SELECT 1 FROM users')).rowCount).toBe(1);
  });
});

describe('POST /api/auth/login', () => {
  test('returns a working token, with the email in any letter case', async () => {
    const { user } = (await signup(sara)).body;
    const res = await login({ email: 'SARA@example.test', password: sara.password });
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ token: expect.any(String), user });
    expect((await me(`Bearer ${res.body.token}`)).body).toEqual({ user });
  });

  test('gives the same answer for an unknown email and a wrong password', async () => {
    await signup(sara);
    const wrong = await login({ email: sara.email, password: 'wrong password' });
    const unknown = await login({ email: 'nobody@example.test', password: sara.password });
    expect(wrong.status).toBe(401);
    expect(wrong.body).toEqual(errorBody('UNAUTHORIZED'));
    expect([unknown.status, unknown.body]).toEqual([wrong.status, wrong.body]);
  });

  test('does the same password work for an unknown email as for a known one', async () => {
    await signup(sara);
    const verify = vi.spyOn(argon2, 'verify');
    await login({ email: sara.email, password: 'guess' });
    await login({ email: 'nobody@example.test', password: 'guess' });
    expect(verify).toHaveBeenCalledTimes(2);
    const [known, unknown] = verify.mock.calls;
    expect(unknown![1]).toBe('guess');
    // "$argon2id$v=..$m=..,t=..,p=.." decides how long the check takes.
    const settings = (hash: string) => hash.split('$').slice(0, 4);
    expect(settings(unknown![0])).toEqual(settings(known![0]));
  });

  test.each([{}, { email: sara.email }, { password: 'x' }, { email: sara.email, password: '' }, { email: 1, password: 2 }])(
    'rejects incomplete input %j',
    async (body) => {
      const res = await login(body);
      expect(res.status).toBe(400);
      expect(res.body).toEqual(errorBody('INVALID_INPUT'));
    },
  );
});

describe('GET /api/me', () => {
  test('returns the logged-in user and nobody else', async () => {
    const a = (await signup(sara)).body;
    const b = (await signup({ ...sara, name: 'Lee', email: 'lee@example.test', role: 'owner' })).body;
    expect(await me(`Bearer ${a.token}`)).toMatchObject({ status: 200, body: { user: a.user } });
    expect((await me(`Bearer ${b.token}`)).body).toEqual({ user: b.user });
  });

  test('gives tokens an end date', async () => {
    const { token } = (await signup(sara)).body;
    const { iat, exp } = jwt.decode(token) as jwt.JwtPayload;
    expect(exp! - iat!).toBe(7 * 24 * 60 * 60);
  });

  test('rejects missing, broken, forged and expired tokens', async () => {
    const { token, user } = (await signup(sara)).body;
    const claims = { subject: user.id, issuer: 'bookeasy' };
    const bad = [
      undefined,
      '',
      token,
      `Basic ${token}`,
      'Bearer',
      'Bearer nonsense',
      `Bearer ${jwt.sign({}, 'another-secret-another-secret-123', { ...claims, expiresIn: '1h' })}`,
      `Bearer ${jwt.sign({}, SECRET, { ...claims, expiresIn: -10 })}`,
      `Bearer ${jwt.sign({}, '', { ...claims, algorithm: 'none' })}`,
      `Bearer ${jwt.sign({}, SECRET, { subject: user.id, issuer: 'someone-else', expiresIn: '1h' })}`,
    ];
    for (const header of bad) {
      const res = await me(header);
      expect(res.status, String(header)).toBe(401);
      expect(res.body).toEqual(errorBody('UNAUTHORIZED'));
    }
  });

  test('rejects the token of a deleted user', async () => {
    const { token } = (await signup(sara)).body;
    await pool.query('DELETE FROM users');
    expect((await me(`Bearer ${token}`)).status).toBe(401);
  });
});

describe('error format', () => {
  test.each([
    ['broken JSON', '{"email":'],
    ['a plain value', '"hello"'],
    ['a list', '[]'],
    ['a huge body', JSON.stringify({ name: 'a'.repeat(20_000) })],
  ])('%s gives 400', async (_name, body) => {
    const res = await signup(body);
    expect(res.status).toBe(400);
    expect(res.body).toEqual(errorBody('INVALID_INPUT'));
  });

  test('a body that is not sent as JSON gives 400', async () => {
    const res = await call('POST', '/api/auth/login', 'email=a', { 'Content-Type': 'text/plain' });
    expect([res.status, res.body]).toEqual([400, errorBody('INVALID_INPUT')]);
  });

  test('unknown paths give 404', async () => {
    const res = await call('GET', '/api/nothing');
    expect([res.status, res.body]).toEqual([404, errorBody('NOT_FOUND')]);
  });

  test('a database failure gives 500 without details', async () => {
    const log = vi.spyOn(console, 'error').mockImplementation(() => {});
    const deadPool = new pg.Pool({ connectionString: testDatabaseUrl('bookeasy_missing_test') });
    const root = await startApp({ pool: deadPool });
    const res = await call('POST', '/api/auth/login', { email: sara.email, password: 'x' }, {}, root);
    expect(res.status).toBe(500);
    expect(res.body).toEqual({ error: { code: 'INTERNAL_ERROR', message: 'Something went wrong' } });
    expect(log).toHaveBeenCalled();
    await deadPool.end();
  });
});

test('rate limit: 429 after too many tries, readable by the browser app', async () => {
  const root = await startApp({ authRateLimit: 2 });
  const attempt = (path: string) => call('POST', path, {}, { Origin: ORIGIN }, root);
  expect((await attempt('/api/auth/login')).status).toBe(400);
  expect((await attempt('/api/auth/login')).status).toBe(400);
  const res = await attempt('/api/auth/login');
  expect([res.status, res.body]).toEqual([429, errorBody('RATE_LIMITED')]);
  expect(res.headers.get('access-control-allow-origin')).toBe(ORIGIN);
  expect(Number(res.headers.get('retry-after'))).toBeGreaterThan(0);
  expect((await attempt('/api/auth/signup')).status).toBe(400); // Counted separately.
});

test('rate limit: sign up gives 429 past its limit and creates no account', async () => {
  const root = await startApp({ authRateLimit: 2 });
  const attempt = (n: number) =>
    call('POST', '/api/auth/signup', { ...sara, email: `user${n}@example.test` }, {}, root);
  expect((await attempt(1)).status).toBe(201);
  expect((await attempt(2)).status).toBe(201);
  const res = await attempt(3);
  expect([res.status, res.body]).toEqual([429, errorBody('RATE_LIMITED')]);
  expect((await pool.query('SELECT 1 FROM users')).rowCount).toBe(2);
});

describe('rate limit and X-Forwarded-For', () => {
  const attempt = async (root: string, forwardedFor: string) =>
    (await call('POST', '/api/auth/login', {}, { 'X-Forwarded-For': forwardedFor }, root)).status;

  test('is ignored by default, so a faked address does not help', async () => {
    const root = await startApp({ authRateLimit: 1 });
    expect(await attempt(root, '203.0.113.1')).toBe(400);
    expect(await attempt(root, '203.0.113.2')).toBe(429);
  });

  test('with one trusted proxy, counts each visitor by the address the proxy added', async () => {
    const root = await startApp({ authRateLimit: 1, trustProxyHops: 1 });
    expect(await attempt(root, '203.0.113.1')).toBe(400);
    expect(await attempt(root, '203.0.113.2')).toBe(400);
    // Only the last address comes from the proxy; anything before it was sent by the visitor.
    expect(await attempt(root, '198.51.100.9, 203.0.113.1')).toBe(429);
  });
});

describe('CORS', () => {
  const preflight = (origin: string, root = base) =>
    fetch(`${root}/api/me`, {
      method: 'OPTIONS',
      headers: {
        Origin: origin,
        'Access-Control-Request-Method': 'GET',
        'Access-Control-Request-Headers': 'authorization,content-type',
      },
    });

  test.each(['http://localhost', ORIGIN, 'http://127.0.0.1:8080'])('allows %s', async (origin) => {
    const res = await preflight(origin);
    expect(res.status).toBe(204);
    expect(res.headers.get('access-control-allow-origin')).toBe(origin);
    expect(res.headers.get('access-control-allow-headers')?.toLowerCase()).toContain('authorization');
  });

  test.each(['https://evil.example', 'http://localhost.evil.example', 'http://evil.example/http://localhost'])(
    'does not allow %s',
    async (origin) => {
      expect((await preflight(origin)).headers.get('access-control-allow-origin')).toBeNull();
    },
  );

  test('allows no other site in production', async () => {
    const root = await startApp({ allowLocalOrigins: false });
    expect((await preflight(ORIGIN, root)).headers.get('access-control-allow-origin')).toBeNull();
  });
});
