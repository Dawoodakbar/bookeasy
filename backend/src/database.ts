import type { Pool, PoolClient } from 'pg';

/** Anything that can run a query: the pool, or one connection inside a transaction. */
export type Database = Pick<PoolClient, 'query'>;

/** Runs work in one transaction: everything is saved, or nothing is. */
export async function inTransaction<T>(pool: Pool, work: (db: Database) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  // A connection lost between two queries must not crash the server; the next query reports it.
  const ignore = () => {};
  client.on('error', ignore);
  let broken = false;
  try {
    await client.query('BEGIN');
    const result = await work(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {
      broken = true;
    });
    throw err;
  } finally {
    client.off('error', ignore);
    client.release(broken);
  }
}

/**
 * A transaction in which nobody else can change this business's setup. Use it when a change
 * takes several steps or depends on other rows, so two requests at once run one after the other.
 */
export function changeBusiness<T>(pool: Pool, businessId: string, work: (db: Database) => Promise<T>): Promise<T> {
  return inTransaction(pool, async (db) => {
    await db.query('SELECT 1 FROM businesses WHERE id = $1 FOR NO KEY UPDATE', [businessId]);
    return work(db);
  });
}
