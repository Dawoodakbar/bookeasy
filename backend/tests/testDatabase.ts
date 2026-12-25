import pg from 'pg';

const SERVER = process.env.TEST_DATABASE_SERVER ?? 'postgres://bookeasy@127.0.0.1:5433';

export const testDatabaseUrl = (name = 'bookeasy_test') => `${SERVER}/${name}`;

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
