import type { RequestHandler } from 'express';
import type { Pool } from 'pg';

/** Says whether the API can reach its database. Give it its own small pool: see HEALTH_LIMITS. */
export function health(pool: Pool): RequestHandler {
  // Requests at the same moment share one check, so asking often costs nothing extra.
  let checking: Promise<unknown> | undefined;
  return async (_req, res) => {
    checking ??= pool.query('SELECT 1').finally(() => {
      checking = undefined;
    });
    await checking;
    res.json({ status: 'ok' });
  };
}
