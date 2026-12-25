import { existsSync } from 'node:fs';
import { join } from 'node:path';

const envFile = join(import.meta.dirname, '..', '.env');

/** Loads backend/.env. Variables that are already set win over the file. */
export function loadEnvFile(): void {
  if (existsSync(envFile)) process.loadEnvFile(envFile);
}

type Env = Record<string, string | undefined>;

export function readDatabaseUrl(env: Env): string {
  if (!env.DATABASE_URL) throw new Error('DATABASE_URL is missing. Set it in backend/.env (see .env.example).');
  return env.DATABASE_URL;
}

export function readConfig(env: Env) {
  const jwtSecret = env.JWT_SECRET ?? '';
  if (jwtSecret.length < 32) {
    throw new Error('JWT_SECRET is missing or shorter than 32 characters. Set it in backend/.env (see .env.example).');
  }
  return {
    databaseUrl: readDatabaseUrl(env),
    jwtSecret,
    host: env.HOST || '127.0.0.1',
    port: readInteger(env, 'PORT', 3100, 1, 65535),
    authRateLimit: readInteger(env, 'AUTH_RATE_LIMIT', 20, 1, 1_000_000),
    trustProxyHops: readInteger(env, 'TRUST_PROXY_HOPS', 0, 0, 10),
    allowLocalOrigins: env.NODE_ENV !== 'production',
  };
}

function readInteger(env: Env, name: string, fallback: number, min: number, max: number): number {
  const text = env[name];
  if (!text) return fallback;
  const value = Number(text);
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new Error(`${name} must be a whole number from ${min} to ${max}.`);
  }
  return value;
}
