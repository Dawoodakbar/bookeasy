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

describe('002_business_setup.sql', () => {
  const add002 = async () =>
    writeFile(join(dir, '002_business_setup.sql'), await readFile(join(MIGRATIONS_DIR, '002_business_setup.sql')));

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

const add = async (...names: string[]) => {
  for (const name of names) await writeFile(join(dir, name), await readFile(join(MIGRATIONS_DIR, name)));
};

describe('003_business_code.sql', () => {
  const CODE = /^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/;
  const addBusinesses = (from: number, to: number) =>
    query(`WITH owners AS (
        INSERT INTO users (name, email, password_hash, role)
        SELECT 'Owner', n || '@example.test', 'x', 'owner' FROM generate_series(${from}, ${to}) n RETURNING id
      )
      INSERT INTO businesses (owner_id, name, address, timezone, currency)
      SELECT id, 'Dental', 'Street 1', 'Asia/Karachi', 'PKR' FROM owners RETURNING id`);

  test('gives existing and new businesses their own valid code', async () => {
    await add('002_business_setup.sql');
    await migrate(url, dir);
    const old = await addBusinesses(1, 300);
    await add('003_business_code.sql');
    expect(await migrate(url, dir)).toEqual(['003_business_code.sql']);
    await addBusinesses(301, 600);
    const rows = await query('SELECT id, name, code FROM businesses');
    expect(rows).toHaveLength(600);
    expect(new Set(rows.map((row) => row.code)).size).toBe(600);
    for (const row of rows) expect(row.code).toMatch(CODE);
    expect(rows.map((row) => row.id)).toEqual(expect.arrayContaining(old.map((row) => row.id)));
  });

  test('tries again when an existing business would get a code that is taken', async () => {
    await add('002_business_setup.sql');
    await migrate(url, dir);
    await addBusinesses(1, 3);
    // The migration calls random(). Here our own version is found first: it gives the code 222222
    // three times (6 draws each), and only then others.
    await query(`ALTER DATABASE ${NAME} SET search_path = public, pg_catalog`);
    await query('CREATE SEQUENCE draws');
    await query(`CREATE FUNCTION public.random() RETURNS float8 LANGUAGE sql VOLATILE AS $$
      SELECT CASE WHEN n <= 18 THEN 0 WHEN n <= 24 THEN 0.5 ELSE 0.9 END FROM (SELECT nextval('draws') AS n) AS draw $$`);
    await add('003_business_code.sql');
    expect(await migrate(url, dir)).toEqual(['003_business_code.sql']);
    const rows = await query('SELECT code FROM businesses ORDER BY code');
    expect(rows.map((row) => row.code)).toEqual(['222222', 'HHHHHH', 'WWWWWW']);
    expect(await query('SELECT last_value::int AS draws FROM draws')).toEqual([{ draws: 30 }]); // 5 codes for 3 businesses.
  });

  test('on a fresh database, refuses missing, repeated and malformed codes', async () => {
    await add('002_business_setup.sql', '003_business_code.sql');
    expect(await migrate(url, dir)).toHaveLength(3);
    await addBusinesses(1, 2);
    await expect(query("UPDATE businesses SET code = 'AAAAAA'")).rejects.toThrow('businesses_code_key');
    await expect(query('UPDATE businesses SET code = NULL')).rejects.toThrow('null');
    for (const code of ['AAAAA', 'AAAAAAA', 'aaaaaa', 'AAAAA0', 'AAAAAI', '']) {
      await expect(query(`UPDATE businesses SET code = '${code}'`)).rejects.toThrow('businesses_code_check');
    }
  });
});

describe('004_bookings.sql', () => {
  const before = ['002_business_setup.sql', '003_business_code.sql'];
  const customer = "(SELECT id FROM users WHERE role = 'customer')";
  const insert = (columns: string, values: string) =>
    query(`INSERT INTO appointments (staff_id, service_id, starts_at, ends_at, ${columns})
      SELECT id, id, moment, moment + interval '30 minutes', ${values}
      FROM staff, (SELECT coalesce(max(ends_at), '2028-01-01Z') AS moment FROM appointments) AS latest`);

  test('gives existing appointments the price and currency of their service and business', async () => {
    await add(...before);
    await migrate(url, dir);
    await query(oldData);
    await query(`INSERT INTO users (id, name, email, password_hash, role)
      VALUES ('00000000-0000-4000-8000-000000000002', 'Second', 'second@example.test', 'x', 'owner');
      INSERT INTO businesses (id, owner_id, name, address, timezone, currency)
        SELECT id, id, 'B', 'B', 'Europe/London', 'GBP' FROM users WHERE name = 'Second';
      INSERT INTO staff (id, business_id, name) SELECT id, id, 'Archived' FROM businesses WHERE name = 'B';
      INSERT INTO services (id, business_id, name, duration_min, price_cents, archived_at)
        SELECT id, id, 'Archived', 30, 70, now() FROM businesses WHERE name = 'B';
      INSERT INTO appointments (guest_name, staff_id, service_id, starts_at, ends_at, status)
        SELECT 'Bea', id, id, '2027-01-12T08:00Z', '2027-01-12T08:30Z', 'cancelled' FROM staff WHERE name = 'Archived'`);
    const old = await query('SELECT * FROM appointments ORDER BY guest_name');
    await add('004_bookings.sql');
    expect(await migrate(url, dir)).toEqual(['004_bookings.sql']);
    expect(await query('SELECT * FROM appointments ORDER BY guest_name')).toEqual([
      { ...old[0], price_cents: 5000, currency: 'PKR', request_id: null },
      { ...old[1], price_cents: 70, currency: 'GBP', request_id: null },
    ]);
  });

  test('a request ID is unique per customer; guests have none; price and currency are needed', async () => {
    await add(...before);
    await migrate(url, dir);
    await query(oldData);
    await add('004_bookings.sql');
    await migrate(url, dir);
    await query("INSERT INTO users (name, email, password_hash, role) VALUES ('C', 'c@example.test', 'x', 'customer')");
    const id = `'${'a'.repeat(8)}-0000-4000-8000-000000000000'::uuid`;
    const booked = 'price_cents, currency, customer_id, request_id';
    await insert(booked, `1, 'PKR', ${customer}, ${id}`);
    await expect(insert(booked, `1, 'PKR', ${customer}, ${id}`)).rejects.toThrow('appointments_request_key');
    await insert(booked, `1, 'PKR', (SELECT id FROM users WHERE role = 'owner'), ${id}`); // Someone else.
    for (let i = 0; i < 2; i++) await insert('price_cents, currency, guest_name', "0, 'PKR', 'Ali'");
    await expect(insert('price_cents, currency, guest_name', "-1, 'PKR', 'Ali'")).rejects.toThrow('price_cents_check');
    await expect(insert('price_cents, guest_name', "1, 'Ali'")).rejects.toThrow('currency');
    await expect(insert('currency, guest_name', "'PKR', 'Ali'")).rejects.toThrow('price_cents');
  });
});
