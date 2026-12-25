import type { Pool } from 'pg';

/** Timezones known to both Node.js and PostgreSQL. Reads the database once, then remembers. */
export function timezoneList(pool: Pool): () => Promise<string[]> {
  let known: string[] | undefined;
  return async () => {
    if (!known) {
      const { rows } = await pool.query<{ name: string }>('SELECT name FROM pg_timezone_names');
      const inDatabase = new Set(rows.map((row) => row.name));
      known = Intl.supportedValuesOf('timeZone').filter((name) => inDatabase.has(name));
    }
    return known;
  };
}
