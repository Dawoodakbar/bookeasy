import pg from 'pg';
import { ConfigError } from './config.js';
import { isDatabaseUnavailable } from './database.js';
import { describeCause } from './log.js';

/** One clear line for a problem that stops the server or the migrations from starting. */
export function describeStartProblem(err: unknown): string {
  if (err instanceof ConfigError) return err.message;
  if (isDatabaseUnavailable(err)) return 'the database cannot be reached. Start it with "scripts/db.sh start".';
  const code = err instanceof pg.DatabaseError ? err.code : undefined;
  if (code === '3D000') return 'the database named in DATABASE_URL does not exist.';
  if (code?.startsWith('28')) return 'the database refused the login in DATABASE_URL.';
  return describeCause(err);
}

/** The same for opening the server's own address, where the same codes mean something else. */
export function describeListenProblem(err: Error & { code?: string }, port: number): string {
  switch (err.code) {
    case 'EADDRINUSE':
      return `port ${port} is already used by another program. Stop it, or set another PORT in backend/.env.`;
    case 'EACCES':
      return `this account may not use port ${port}. Set a PORT above 1023 in backend/.env.`;
    case 'EADDRNOTAVAIL':
    case 'ENOTFOUND':
    case 'EAI_AGAIN':
      return 'HOST is not an address of this computer. Correct it in backend/.env.';
    default:
      return `the server cannot listen on port ${port}: ${describeCause(err)}`;
  }
}
