import type { Pool } from 'pg';
import { queueReminders, sendNextEmail } from './emails.js';
import { describeCause, logLine, type Log } from './log.js';
import type { SendMail } from './mailer.js';

interface EmailJobOptions {
  pool: Pool;
  send: SendMail;
  /** For the codes in emails. The API must have the same one. */
  secret: string;
  log?: Log;
  now?: () => Date;
  everyMs?: number;
}

/** Sends what is due, again and again, next to answering requests. Several servers can do this at once. */
export function startEmailJob(options: EmailJobOptions) {
  const { pool, send, secret, log = console.error, now = () => new Date(), everyMs = 15_000 } = options;
  let isStopping = false;
  let hasTrouble = false;
  let timer: NodeJS.Timeout | undefined;

  const work = async () => {
    try {
      await queueReminders(pool, now());
      while (!isStopping && (await sendNextEmail({ pool, send, secret, now, log })));
      hasTrouble = false;
    } catch (err) {
      // Usually the database is off. One line is enough, not one every few seconds.
      if (!hasTrouble) log(logLine({ event: 'emailJobFailed', cause: describeCause(err) }));
      hasTrouble = true;
    }
    if (!isStopping) timer = setTimeout(run, everyMs);
  };
  let running: Promise<void> = Promise.resolve();
  const run = () => {
    running = work();
  };
  run();

  /** Takes no new emails, and resolves when the one being sent is done. */
  return () => {
    isStopping = true;
    clearTimeout(timer);
    return running;
  };
}
