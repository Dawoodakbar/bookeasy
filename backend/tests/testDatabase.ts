import pg from 'pg';

const SERVER = process.env.TEST_DATABASE_SERVER ?? 'postgres://bookeasy@127.0.0.1:5433';

export const WORKERS = 4;
const TEMPLATE = 'bookeasy_test';

/** Test files run at the same time and empty the tables, so each worker has its own database. */
const databaseOf = (worker: number) => `bookeasy_${'x'.repeat(worker)}_test`;

export const testDatabaseUrl = (name = databaseOf(Number(process.env.VITEST_POOL_ID ?? 1))) => `${SERVER}/${name}`;

/** Creates the database of every worker, with all tables. */
export async function createWorkerDatabases(migrate: (url: string) => Promise<unknown>): Promise<void> {
  await recreateDatabase(TEMPLATE);
  await migrate(testDatabaseUrl(TEMPLATE));
  for (let worker = 1; worker <= WORKERS; worker++) {
    await dropDatabase(databaseOf(worker));
    await runOnServer(`CREATE DATABASE ${databaseOf(worker)} TEMPLATE ${TEMPLATE}`);
  }
}

/** Drops and creates a database. Refuses any name that is not clearly for tests. */
export async function recreateDatabase(name: string): Promise<void> {
  await dropDatabase(name);
  await runOnServer(`CREATE DATABASE ${name}`);
}

export async function dropDatabase(name: string): Promise<void> {
  if (!/^bookeasy_[a-z_]*test$/.test(name)) throw new Error(`${name} is not a test database`);
  await runOnServer(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
}

async function runOnServer(sql: string): Promise<void> {
  const client = new pg.Client({ connectionString: testDatabaseUrl('postgres') });
  await client.connect();
  try {
    await client.query(sql);
  } finally {
    await client.end();
  }
}
