import cors from 'cors';
import express, { type Express, type Response } from 'express';
import { rateLimit, type Options } from 'express-rate-limit';
import type { Pool } from 'pg';
import { accountRoutes } from './account.js';
import { appointmentRoutes } from './appointments.js';
import { authRoutes, currentUser, requireCustomer, requireOwner, requireUser } from './auth.js';
import { businessRoutes } from './business.js';
import { addRequestId, handleErrors, limitTime, pathNotFound } from './errorHandling.js';
import { ApiError } from './errors.js';
import { health } from './health.js';
import type { Log } from './log.js';
import { practiceRoutes } from './practices.js';
import { REQUEST_LIMIT_MS } from './timeouts.js';
import { timezoneList } from './timezones.js';

export interface AppOptions {
  pool: Pool;
  /** A separate connection for GET /health. */
  healthPool: Pool;
  jwtSecret: string;
  /** Tries per 15 minutes, per IP address, counted separately for each path of LIMITED_PATHS. */
  authRateLimit: number;
  /** Requests per minute, per user, for all /practices and /appointments paths together. */
  practiceRateLimit: number;
  /** How many proxies in front of the server to trust for the visitor's IP address; 0 = none. */
  trustProxyHops: number;
  /** Lets web pages on localhost call the API (the Flutter app in Chrome). */
  allowLocalOrigins: boolean;
  /** Where log lines go; the terminal by default. */
  log?: Log;
  /** Requests that take longer than this get a 503. */
  requestLimitMs?: number;
  /** The clock; tests replace it. */
  now?: () => Date;
}

const MAX_BODY_BYTES = 16 * 1024;
/** Where somebody could guess passwords or codes, or make many accounts or emails. */
const LIMITED_PATHS = ['/auth/signup', '/auth/login', '/auth/forgot-password', '/auth/reset-password', '/account'];
const LOCAL_ORIGIN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

export function createApp(options: AppOptions): Express {
  const { pool, jwtSecret, authRateLimit, practiceRateLimit, trustProxyHops, allowLocalOrigins } = options;
  const { log = console.error, requestLimitMs = REQUEST_LIMIT_MS } = options;
  const now = options.now ?? (() => new Date());
  const app = express();
  app.disable('x-powered-by');
  app.disable('etag');
  // Always a number, never `true`: that would let anyone fake their IP address and skip the rate limit.
  app.set('trust proxy', trustProxyHops);

  app.use(addRequestId);
  // CORS comes before everything that can fail, so the browser app can read every error.
  app.use(
    cors({
      origin: allowLocalOrigins ? LOCAL_ORIGIN : false,
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      allowedHeaders: ['Authorization', 'Content-Type'],
      exposedHeaders: ['Retry-After'],
      maxAge: 600,
    }),
  );
  app.use((_req, res, next) => {
    res.set('Cache-Control', 'no-store'); // Responses hold tokens and personal data.
    next();
  });

  app.get('/api/health', health(options.healthPool));
  for (const path of LIMITED_PATHS) {
    app.use(`/api${path}`, authLimiter(authRateLimit));
  }
  app.use((req, _res, next) => {
    // express.json would first receive all of it, and only then refuse it.
    if (Number(req.headers['content-length']) > MAX_BODY_BYTES) throw new ApiError('BODY_TOO_LARGE');
    next();
  });
  app.use(express.json({ limit: MAX_BODY_BYTES }));
  app.use((req, _res, next) => {
    // express.json skips a body that is not labelled as JSON.
    const hasBody = req.headers['transfer-encoding'] !== undefined || Number(req.headers['content-length']) > 0;
    if (hasBody && req.body === undefined) throw new ApiError('INVALID_JSON');
    next();
  });
  app.use(limitTime(requestLimitMs, log));

  app.use('/api/auth', authRoutes(pool, jwtSecret, now));
  const loggedIn = requireUser(pool, jwtSecret);
  app.get('/api/me', loggedIn, (_req, res) => {
    res.json({ user: currentUser(res) });
  });
  app.use('/api/account', loggedIn, accountRoutes(pool, jwtSecret, now));

  const timezones = timezoneList(pool);
  app.get('/api/timezones', loggedIn, async (_req, res) => {
    res.json({ timezones: await timezones() });
  });
  app.use('/api/business', loggedIn, requireOwner, businessRoutes({ pool, timezones, now }));
  const limited = practiceLimiter(practiceRateLimit); // One counter for both.
  app.use('/api/practices', loggedIn, limited, practiceRoutes(pool, now));
  app.use('/api/appointments', loggedIn, limited, requireCustomer, appointmentRoutes(pool, now));

  app.use(pathNotFound);
  app.use(handleErrors(log));
  return app;
}

/** Per IP address, because most of these people are not logged in. */
const authLimiter = (limit: number) =>
  rateLimit({
    windowMs: 15 * 60 * 1000,
    limit,
    ...limiterAnswer('Too many tries. Please wait a few minutes and try again'),
  });

/** Per user, so people who share an internet connection do not share a limit. Use after requireUser. */
const practiceLimiter = (limit: number) =>
  rateLimit({
    windowMs: 60 * 1000,
    limit,
    keyGenerator: (_req, res) => currentUser(res as Response).id,
    ...limiterAnswer('Too many requests. Please wait a minute and try again'),
  });

const limiterAnswer = (message: string): Partial<Options> => ({
  standardHeaders: 'draft-8', // With this on, the library also sends Retry-After, in seconds.
  legacyHeaders: false,
  handler: (_req, _res, next) => next(new ApiError('RATE_LIMITED', { message })),
});
