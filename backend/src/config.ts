import { existsSync } from 'node:fs';
import { join } from 'node:path';

const envFile = join(import.meta.dirname, '..', '.env');

/** A mistake in the settings. Its message is safe to show and says what to do. */
export class ConfigError extends Error {}

/** Loads backend/.env. Variables that are already set win over the file. */
export function loadEnvFile(file = envFile): void {
  if (!existsSync(file)) {
    // Without the file, everything needed must already be set, as on a hosted server.
    if (process.env.DATABASE_URL) return;
    throw new ConfigError('backend/.env is missing. Copy .env.example to .env and fill in JWT_SECRET.');
  }
  try {
    process.loadEnvFile(file);
  } catch {
    throw new ConfigError('backend/.env could not be read.');
  }
}

type Env = Record<string, string | undefined>;

export function readDatabaseUrl(env: Env): string {
  if (!env.DATABASE_URL) throw new ConfigError('DATABASE_URL is missing. Set it in backend/.env (see .env.example).');
  // Never show the address itself: it can contain a password.
  if (!/^postgres(ql)?:$/.test(URL.parse(env.DATABASE_URL)?.protocol ?? '')) {
    throw new ConfigError('DATABASE_URL is not a postgres:// address. Correct it in backend/.env (see .env.example).');
  }
  return env.DATABASE_URL;
}

export function readConfig(env: Env) {
  const jwtSecret = env.JWT_SECRET ?? '';
  if (jwtSecret.length < 32) {
    throw new ConfigError('JWT_SECRET is missing or shorter than 32 characters. Set it in backend/.env (see .env.example).');
  }
  return {
    databaseUrl: readDatabaseUrl(env),
    jwtSecret,
    host: env.HOST || '127.0.0.1',
    port: readInteger(env, 'PORT', 3100, 1, 65535),
    authRateLimit: readInteger(env, 'AUTH_RATE_LIMIT', 20, 1, 1_000_000),
    practiceRateLimit: readInteger(env, 'PRACTICE_RATE_LIMIT', 120, 1, 1_000_000),
    trustProxyHops: readInteger(env, 'TRUST_PROXY_HOPS', 0, 0, 10),
    allowLocalOrigins: env.NODE_ENV !== 'production',
  };
}

function readInteger(env: Env, name: string, fallback: number, min: number, max: number): number {
  const text = env[name];
  if (!text) return fallback;
  const value = Number(text);
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new ConfigError(`${name} must be a whole number from ${min} to ${max}.`);
  }
  return value;
}
