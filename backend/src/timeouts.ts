/**
 * Every time limit, in milliseconds, in one place because they depend on each other.
 * The app stops waiting after 15 seconds, so everything here must end before that.
 */
export const REQUEST_LIMIT_MS = 12_000;

/** How long a client may take to send its whole request. */
export const UPLOAD_LIMIT_MS = 15_000;

/** When stopping normally, every running request still gets its answer. */
export const NORMAL_STOP_MS = REQUEST_LIMIT_MS + 1000;
export const CRASH_STOP_MS = 3000;

export const DATABASE_LIMITS = {
  // Waiting for someone else's change. Shorter than the next one, so that when stuck changes hold
  // every connection, the people waiting behind them are still served. (Not when even more stuck
  // changes are already waiting in front of them.)
  lock_timeout: 2000,
  connectionTimeoutMillis: 3000, // Waiting for a free or new connection.
  statement_timeout: 5000, // PostgreSQL stops a slow query itself.
  query_timeout: 6000, // We stop waiting when PostgreSQL does not answer at all.
  idle_in_transaction_session_timeout: 10_000,
};

/** The health check has its own connection, so a busy server does not look like a dead database. */
export const HEALTH_LIMITS = { max: 1, connectionTimeoutMillis: 1500, query_timeout: 1500 };
