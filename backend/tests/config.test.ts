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
  const mail = { SMTP_URL: 'smtps://mail.example.com', MAIL_FROM: 'hello@example.com' };
  expect(readConfig({ ...env, ...mail, NODE_ENV: 'production' }).allowLocalOrigins).toBe(false);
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

test('mail goes to a folder in development, and needs a server in production', () => {
  expect(readConfig(env).mail).toMatchObject({ smtpUrl: null, folder: expect.stringMatching(/backend\/outbox$/) });
  expect(() => readConfig({ ...env, NODE_ENV: 'production' })).toThrow('SMTP_URL is missing');
});

test('checks the mail settings without showing the password', () => {
  const SMTP_URL = 'smtps://user:hunter2@mail.example.com';
  for (const MAIL_FROM of ['hello@example.com', 'BookEasy <hello@example.com>']) {
    expect(readConfig({ ...env, SMTP_URL, MAIL_FROM }).mail).toMatchObject({ smtpUrl: SMTP_URL, from: MAIL_FROM });
  }
  for (const MAIL_FROM of [undefined, 'BookEasy', 'BookEasy <hello>', 'a@b.c, d@e.f', 'a@b.c\nBcc: d@e.f']) {
    expect(() => readConfig({ ...env, SMTP_URL, MAIL_FROM })).toThrow(/^MAIL_FROM/);
  }
  const wrong = () => readConfig({ ...env, SMTP_URL: 'https://user:hunter2@mail.example.com' });
  expect(wrong).toThrow('SMTP_URL is not');
  expect(wrong).not.toThrow('hunter2');
});
