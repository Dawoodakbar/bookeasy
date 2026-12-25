import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import pg from 'pg';
import { afterAll, afterEach, beforeEach, describe, expect, test } from 'vitest';
import { migrate, MIGRATIONS_DIR } from '../src/migrations.js';
import { dropDatabase, recreateDatabase, testDatabaseUrl } from './testDatabase.js';

const NAME = 'bookeasy_migrations_test';
const url = testDatabaseUrl(NAME);
let dir: string;

beforeEach(async () => {
  await recreateDatabase(NAME);
  dir = await mkdtemp(join(tmpdir(), 'bookeasy-migrations-'));
  await writeFile(join(dir, '001_init.sql'), await readFile(join(MIGRATIONS_DIR, '001_init.sql')));
});
afterEach(() => rm(dir, { recursive: true }));
afterAll(() => dropDatabase(NAME));

async function query(sql: string) {
  const client = new pg.Client({ connectionString: url });
  await client.connect();
  try {
    return (await client.query(sql)).rows;
  } finally {
    await client.end();
  }
}

test('applies new files once, in order', async () => {
  await writeFile(join(dir, '003_b.sql'), 'ALTER TABLE t ADD b int');
  await writeFile(join(dir, '002_a.sql'), 'CREATE TABLE t (a int)');
  expect(await migrate(url, dir)).toEqual(['001_init.sql', '002_a.sql', '003_b.sql']);
  expect(await migrate(url, dir)).toEqual([]);
});

test('treats 001 as done when scripts/db.sh already applied it', async () => {
  await query(await readFile(join(dir, '001_init.sql'), 'utf8'));
  await writeFile(join(dir, '002_a.sql'), 'CREATE TABLE t (a int)');
  expect(await migrate(url, dir)).toEqual(['002_a.sql']);
  expect(await query('SELECT name FROM schema_migrations ORDER BY name')).toEqual([
    { name: '001_init.sql' },
    { name: '002_a.sql' },
  ]);
});

test('undoes a failed migration completely', async () => {
  await writeFile(join(dir, '002_bad.sql'), 'CREATE TABLE t (a int); SELECT nonsense;');
  await expect(migrate(url, dir)).rejects.toThrow('002_bad.sql');
  expect(await query("SELECT to_regclass('t') AS t")).toEqual([{ t: null }]);
  expect(await query('SELECT name FROM schema_migrations')).toEqual([{ name: '001_init.sql' }]);
});

test('two runs at the same time apply each file once', async () => {
  const results = await Promise.all([migrate(url, dir), migrate(url, dir)]);
  expect(results.flat()).toEqual(['001_init.sql']);
});

describe('002_business_setup.sql', () => {
  const add002 = async () =>
    writeFile(join(dir, '002_business_setup.sql'), await readFile(join(MIGRATIONS_DIR, '002_business_setup.sql')));
  const oldData = `
    INSERT INTO users (id, name, email, password_hash, role)
      VALUES ('00000000-0000-4000-8000-000000000001', 'Owner', 'o@example.test', 'x', 'owner');
    INSERT INTO businesses (id, owner_id, name, address, timezone, currency)
      SELECT id, id, 'Dental', 'Street 1', 'Asia/Karachi', 'PKR' FROM users;
    INSERT INTO staff (id, business_id, name) SELECT id, id, 'Dr. Sara' FROM businesses;
    INSERT INTO services (id, business_id, name, duration_min, price_cents)
      SELECT id, id, 'Cleaning', 30, 5000 FROM businesses;
    INSERT INTO working_hours (staff_id, weekday, start_time, end_time) SELECT id, 1, '09:00', '17:00' FROM staff;
    INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at)
      SELECT 'Ali', id, id, '2027-01-12T08:00Z', '2027-01-12T08:30Z' FROM staff;`;

  test('runs on a database at 001 and keeps its data', async () => {
    await migrate(url, dir);
    await query(oldData);
    const appointments = await query('SELECT * FROM appointments');
    await add002();
    expect(await migrate(url, dir)).toEqual(['002_business_setup.sql']);
    expect(await query('SELECT * FROM appointments')).toEqual(appointments);
    expect(await query('SELECT name, archived_at FROM staff')).toEqual([{ name: 'Dr. Sara', archived_at: null }]);
    expect(await query('SELECT name, archived_at FROM services')).toEqual([{ name: 'Cleaning', archived_at: null }]);
    expect(await query('SELECT 1 FROM working_hours')).toHaveLength(1);
  });

  test('stops, and changes nothing, when time_off has rows', async () => {
    await migrate(url, dir);
    await query(oldData);
    await query("INSERT INTO time_off (staff_id, starts_at, ends_at) SELECT id, now(), now() + interval '1 day' FROM staff");
    await add002();
    await expect(migrate(url, dir)).rejects.toThrow('time_off is not empty');
    expect(await query('SELECT starts_at, ends_at FROM time_off')).toHaveLength(1);
    expect(await query("SELECT 1 FROM information_schema.columns WHERE column_name = 'archived_at'")).toEqual([]);
    expect(await query('SELECT name FROM schema_migrations')).toEqual([{ name: '001_init.sql' }]);
  });

  test('gives the same time_off table on a fresh database, with its date check', async () => {
    await add002();
    expect(await migrate(url, dir)).toEqual(['001_init.sql', '002_business_setup.sql']);
    await query(oldData);
    const insert = (start: string, end: string) =>
      query(`INSERT INTO time_off (staff_id, start_date, end_date) SELECT id, '${start}', '${end}' FROM staff`);
    await insert('2027-01-12', '2027-01-12');
    await expect(insert('2027-01-12', '2027-01-11')).rejects.toThrow('time_off_check');
    const indexes = await query("SELECT indexdef FROM pg_indexes WHERE tablename = 'time_off'");
    expect(indexes.map((row) => row.indexdef).join()).toContain('(staff_id, end_date)');
  });
});
