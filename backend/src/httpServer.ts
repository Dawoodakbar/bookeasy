import { createServer, type RequestListener, type ServerResponse } from 'node:http';
import { ConfigError } from './config.js';
import { describeCause, logLine, type Log } from './log.js';
import { describeListenProblem } from './startProblem.js';
import { UPLOAD_LIMIT_MS } from './timeouts.js';

/** A web server that gives up on slow uploads, and can stop without cutting off running requests. */
export function createHttpServer(app: RequestListener, uploadLimitMs = UPLOAD_LIMIT_MS) {
  const server = createServer({
    requestTimeout: uploadLimitMs,
    connectionsCheckingInterval: Math.min(1000, uploadLimitMs), // Node looks for slow ones this often.
  });
  const running = new Set<ServerResponse>();
  let stopping = false;
  server.on('request', (_req, res) => {
    if (stopping) res.setHeader('Connection', 'close');
    running.add(res);
    res.once('close', () => running.delete(res));
  });
  server.on('request', app);

  return {
    server,

    listen: (host: string, port: number, log: Log) =>
      new Promise<void>((resolve, reject) => {
        const fail = (err: Error) => reject(new ConfigError(describeListenProblem(err, port)));
        server.once('error', fail);
        server.listen(port, host, () => {
          server.off('error', fail);
          server.on('error', (err) => log(logLine({ event: 'serverError', cause: describeCause(err) })));
          resolve();
        });
      }),

    /** Lets running requests finish, then cleans up. Resolves after `limitMs` even if that is not done. */
    stop: async (limitMs: number, cleanUp: () => Promise<unknown>) => {
      stopping = true;
      // Otherwise clients keep their connection open for another request, and closing waits for that.
      for (const res of running) if (!res.headersSent) res.setHeader('Connection', 'close');
      const closed = new Promise<void>((resolve) => server.close(() => resolve()));
      server.closeIdleConnections();
      let timer: NodeJS.Timeout | undefined;
      const limit = new Promise<void>((resolve) => {
        timer = setTimeout(resolve, limitMs);
      });
      await Promise.race([closed.then(cleanUp).catch(() => {}), limit]);
      clearTimeout(timer);
    },
  };
}
