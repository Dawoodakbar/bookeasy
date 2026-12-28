import type { Pool } from 'pg';
import { createApp } from './app.js';
import { ConfigError, loadEnvFile, readConfig } from './config.js';
import { createPool, isDatabaseUnavailable } from './database.js';
import { startEmailJob } from './emailJob.js';
import { createHttpServer } from './httpServer.js';
import { describeCause, logLine } from './log.js';
import { createMailer } from './mailer.js';
import { pendingMigrations } from './migrations.js';
import { describeStartProblem } from './startProblem.js';
import { CRASH_STOP_MS, HEALTH_LIMITS, NORMAL_STOP_MS } from './timeouts.js';

let stop = (exitCode: number, _limitMs: number): void => process.exit(exitCode);

// After an unexpected error nobody knows what state the program is in, so log it, let running
// requests finish for a moment, and end. Whatever runs the server can then start a fresh one.
for (const event of ['uncaughtException', 'unhandledRejection'] as const) {
  process.on(event, (err: unknown) => {
    console.error(logLine({ event, cause: describeCause(err) }));
    stop(1, CRASH_STOP_MS);
  });
}

try {
  loadEnvFile();
  const config = readConfig(process.env);

  const pool = createPool(config.databaseUrl);
  const healthPool = createPool(config.databaseUrl, HEALTH_LIMITS);
  for (const each of [pool, healthPool]) {
    // Without this, losing an idle database connection would crash the server.
    each.on('error', (err) => console.error(logLine({ event: 'databaseConnectionLost', cause: describeCause(err) })));
  }
  await checkDatabase(pool);

  let stopEmails = async () => {};
  const server = createHttpServer(createApp({ ...config, pool, healthPool }));
  stop = (exitCode, limitMs) => {
    process.exitCode ||= exitCode;
    stop = (laterCode) => {
      process.exitCode ||= laterCode;
    };
    const emailsDone = stopEmails();
    const cleanUp = async () => {
      await emailsDone;
      await Promise.all([pool.end(), healthPool.end()]);
    };
    void server.stop(limitMs, cleanUp).then(() => process.exit());
  };
  process.once('SIGINT', () => stop(0, NORMAL_STOP_MS));
  process.once('SIGTERM', () => stop(0, NORMAL_STOP_MS));

  await server.listen(config.host, config.port, console.error);
  stopEmails = startEmailJob({ pool, send: createMailer(config.mail), secret: config.jwtSecret });
  console.log(`BookEasy API running at http://${config.host}:${config.port}/api`);
} catch (err) {
  console.error(`Could not start: ${describeStartProblem(err)}`);
  process.exit(1);
}

async function checkDatabase(pool: Pool): Promise<void> {
  try {
    const pending = await pendingMigrations(pool);
    if (pending.length) {
      throw new ConfigError(`the database is missing ${pending.join(', ')}. Run "npm run migrate" in backend/ first.`);
    }
  } catch (err) {
    // A database that is only off can come back, and requests get a clear 503 until then.
    if (!isDatabaseUnavailable(err)) throw err;
    console.error(logLine({ event: 'databaseUnavailableAtStart', cause: describeCause(err) }));
  }
}
