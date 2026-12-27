import pg from 'pg';
import { CONNECTION_MESSAGES, TOO_SLOW } from './database.js';

export type Log = (line: string) => void;

/** One line of JSON, so odd characters cannot break or fake a line. */
export const logLine = (values: Record<string, unknown>): string =>
  JSON.stringify({ time: new Date().toISOString(), ...values });

/**
 * What went wrong, for the server's log. Error messages can contain what people typed, such as
 * `Key (email)=(sara@example.com) already exists`. So this gives names, codes and places in the
 * code, and never the message itself, except for a few fixed ones that name no values.
 */
export function describeCause(err: unknown): string {
  if (!(err instanceof Error)) return `Something that is not an Error was thrown (${typeof err})`;
  if (err instanceof pg.DatabaseError) {
    const { code, table, column, constraint } = err;
    const details = Object.entries({ table, column, constraint }).filter(([, value]) => value);
    const hint = code === '42P01' || code === '42703' ? ' (something is missing: was "npm run migrate" run?)' : '';
    return [`PostgreSQL ${code}${hint}`, ...details.map(([name, value]) => `${name} ${value}`), ...places(err)].join(', ');
  }
  const { code } = err as { code?: unknown };
  const what = SAFE_MESSAGES.has(err.message) ? err.message : `${err.name}${typeof code === 'string' ? ` ${code}` : ''}`;
  const because = err.cause === undefined ? [] : [`because of ${describeCause(err.cause)}`];
  return [what, ...places(err), ...because].join(', ');
}

const SAFE_MESSAGES = new Set([...CONNECTION_MESSAGES, TOO_SLOW]);

/** Where it happened: up to three places in our own code, or else the first one anywhere. */
function places(err: Error): string[] {
  // The stack begins with the message, so cut that off first.
  const stack = err.stack ?? '';
  const afterMessage = err.message ? stack.split(err.message).slice(1).join('') : stack;
  const all = afterMessage.split('\n').filter((line) => /^\s+at .+:\d+:\d+\)?$/.test(line)).map((line) => line.trim());
  const ours = all.filter((line) => !line.includes('node_modules') && !line.includes('node:'));
  return (ours.length ? ours.slice(0, 3) : all.slice(0, 1)).map((line) => line.replace(/(file:\/\/)?\/.*\/(?=[^/]+:\d+:\d+)/, ''));
}
