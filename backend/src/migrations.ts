import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import pg from 'pg';
import type { Database } from './database.js';

export const MIGRATIONS_DIR = join(import.meta.dirname, '..', 'db', 'migrations');
const FIRST_MIGRATION = '001_init.sql';
const LOCK_ID = 7265001; // Any fixed number; stops two runners from working at the same time.

export class MigrationError extends Error {}

/** Applies new migrations in order, each in its own transaction. Returns the ones it applied. */
export async function migrate(databaseUrl: string, dir = MIGRATIONS_DIR): Promise<string[]> {
  const files = await listFiles(dir);
  const client = new pg.Client({ connectionString: databaseUrl, connectionTimeoutMillis: 5000 });
  client.on('error', () => {}); // A lost connection must not crash; the next query reports it.
  await client.connect();
  try {
    await client.query('SELECT pg_advisory_lock($1)', [LOCK_ID]);
    await client.query(`CREATE TABLE IF NOT EXISTS schema_migrations (
      name text PRIMARY KEY,
      applied_at timestamptz NOT NULL DEFAULT now()
    )`);
    // scripts/db.sh applies 001 itself, without recording it.
    await client.query(
      `INSERT INTO schema_migrations (name)
       SELECT $1 WHERE to_regclass('users') IS NOT NULL
       ON CONFLICT DO NOTHING`,
      [FIRST_MIGRATION],
    );
    const { rows } = await client.query<{ name: string }>('SELECT name FROM schema_migrations');
    const done = new Set(rows.map((row) => row.name));

    const applied: string[] = [];
    for (const name of files) {
      if (done.has(name)) continue;
      await applyMigration(client, name, await readFile(join(dir, name), 'utf8'));
      applied.push(name);
    }
    return applied;
  } finally {
    await client.end(); // Also releases the lock.
  }
}

async function listFiles(dir: string): Promise<string[]> {
  return (await readdir(dir)).filter((name) => /^\d{3}_.+\.sql$/.test(name)).sort();
}

/** The migrations this version needs that the database does not have yet. Changes nothing. */
export async function pendingMigrations(db: Database, dir = MIGRATIONS_DIR): Promise<string[]> {
  const files = await listFiles(dir);
  const { rows: tables } = await db.query("SELECT 1 WHERE to_regclass('schema_migrations') IS NOT NULL");
  if (!tables.length) return files;
  const { rows } = await db.query<{ name: string }>('SELECT name FROM schema_migrations');
  const done = new Set(rows.map((row) => row.name));
  return files.filter((name) => !done.has(name));
}

async function applyMigration(client: pg.Client, name: string, sql: string): Promise<void> {
  await client.query('BEGIN');
  try {
    await client.query(sql);
    await client.query('INSERT INTO schema_migrations (name) VALUES ($1)', [name]);
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {}); // The first error is the one that explains.
    throw new MigrationError(`Migration ${name} failed: ${(err as Error).message}`, { cause: err });
  }
}
