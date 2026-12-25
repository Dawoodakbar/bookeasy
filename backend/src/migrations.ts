import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import pg from 'pg';

export const MIGRATIONS_DIR = join(import.meta.dirname, '..', 'db', 'migrations');
const FIRST_MIGRATION = '001_init.sql';
const LOCK_ID = 7265001; // Any fixed number; stops two runners from working at the same time.

/** Applies new migrations in order, each in its own transaction. Returns the ones it applied. */
export async function migrate(databaseUrl: string, dir = MIGRATIONS_DIR): Promise<string[]> {
  const files = (await readdir(dir)).filter((name) => /^\d{3}_.+\.sql$/.test(name)).sort();
  const client = new pg.Client({ connectionString: databaseUrl });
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

async function applyMigration(client: pg.Client, name: string, sql: string): Promise<void> {
  await client.query('BEGIN');
  try {
    await client.query(sql);
    await client.query('INSERT INTO schema_migrations (name) VALUES ($1)', [name]);
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK');
    throw new Error(`Migration ${name} failed: ${(err as Error).message}`, { cause: err });
  }
}
