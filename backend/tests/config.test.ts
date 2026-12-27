import { expect, test } from 'vitest';
import { readConfig } from '../src/config.js';

const env = { DATABASE_URL: 'postgres://x/y', JWT_SECRET: 'x'.repeat(32) };

test('uses safe defaults', () => {
  expect(readConfig(env)).toMatchObject({
    host: '127.0.0.1',
    port: 3100,
    authRateLimit: 20,
    practiceRateLimit: 120,
    trustProxyHops: 0,
    allowLocalOrigins: true,
  });
});

test('blocks localhost pages in production', () => {
  expect(readConfig({ ...env, NODE_ENV: 'production' }).allowLocalOrigins).toBe(false);
});

test.each([undefined, '', 'replace-me', 'x'.repeat(31)])('refuses JWT_SECRET %j', (JWT_SECRET) => {
  expect(() => readConfig({ ...env, JWT_SECRET })).toThrow('JWT_SECRET');
});

test('refuses a missing database address and bad numbers', () => {
  expect(() => readConfig({ ...env, DATABASE_URL: undefined })).toThrow('DATABASE_URL');
  expect(() => readConfig({ ...env, PORT: 'abc' })).toThrow('PORT');
  expect(() => readConfig({ ...env, AUTH_RATE_LIMIT: '0' })).toThrow('AUTH_RATE_LIMIT');
  expect(() => readConfig({ ...env, PRACTICE_RATE_LIMIT: '0' })).toThrow('PRACTICE_RATE_LIMIT');
});

test('reads TRUST_PROXY_HOPS as a number only', () => {
  expect(readConfig({ ...env, TRUST_PROXY_HOPS: '1' }).trustProxyHops).toBe(1);
  for (const TRUST_PROXY_HOPS of ['true', '-1', '1.5']) {
    expect(() => readConfig({ ...env, TRUST_PROXY_HOPS })).toThrow('TRUST_PROXY_HOPS');
  }
});
