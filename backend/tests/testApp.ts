import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import pg from 'pg';
import { expect } from 'vitest';
import { createApp, type AppOptions } from '../src/app.js';
import { testDatabaseUrl } from './testDatabase.js';

export const SECRET = 'test-only-secret-that-is-long-enough';

export const pool = new pg.Pool({ connectionString: testDatabaseUrl() });
const servers: Server[] = [];
/** Address of the app started by startDefaultApp. */
export let base: string;

export async function startApp(options: Partial<AppOptions> = {}): Promise<string> {
  const app = createApp({
    pool,
    jwtSecret: SECRET,
    authRateLimit: 10_000,
    trustProxyHops: 0,
    allowLocalOrigins: true,
    ...options,
  });
  const server = createServer(app);
  await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
  servers.push(server);
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
}

export async function call(method: string, path: string, body?: unknown, headers: Record<string, string> = {}, root = base) {
  const res = await fetch(root + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...headers },
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });
  const text = await res.text();
  return { status: res.status, headers: res.headers, body: (text ? JSON.parse(text) : undefined) as any };
}

export const errorBody = (code: string) => ({ error: { code, message: expect.stringMatching(/./) } });

export async function startDefaultApp(): Promise<void> {
  base = await startApp();
}

export async function stopApps(): Promise<void> {
  for (const server of servers) {
    server.closeAllConnections();
    server.close();
  }
  await pool.end();
}
