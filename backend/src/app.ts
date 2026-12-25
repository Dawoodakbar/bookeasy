import cors from 'cors';
import express, { type Express } from 'express';
import { rateLimit } from 'express-rate-limit';
import type { Pool } from 'pg';
import { authRoutes, currentUser, requireOwner, requireUser } from './auth.js';
import { businessRoutes } from './business.js';
import { ApiError, errorHandler, notFoundHandler } from './errors.js';
import { timezoneList } from './timezones.js';

export interface AppOptions {
  pool: Pool;
  jwtSecret: string;
  /** Tries per 15 minutes, per IP address, counted separately for sign up and login. */
  authRateLimit: number;
  /** How many proxies in front of the server to trust for the visitor's IP address; 0 = none. */
  trustProxyHops: number;
  /** Lets web pages on localhost call the API (the Flutter app in Chrome). */
  allowLocalOrigins: boolean;
  /** The clock; tests replace it. */
  now?: () => Date;
}

const LOCAL_ORIGIN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

export function createApp(options: AppOptions): Express {
  const { pool, jwtSecret, authRateLimit, trustProxyHops, allowLocalOrigins, now = () => new Date() } = options;
  const app = express();
  app.disable('x-powered-by');
  app.disable('etag');
  // Always a number, never `true`: that would let anyone fake their IP address and skip the rate limit.
  app.set('trust proxy', trustProxyHops);

  // CORS comes first so the browser app can also read error responses.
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

  for (const path of ['/api/auth/signup', '/api/auth/login']) {
    app.use(path, authLimiter(authRateLimit));
  }
  app.use(express.json({ limit: '16kb' }));

  app.use('/api/auth', authRoutes(pool, jwtSecret));
  const loggedIn = requireUser(pool, jwtSecret);
  app.get('/api/me', loggedIn, (_req, res) => {
    res.json({ user: currentUser(res) });
  });

  const timezones = timezoneList(pool);
  app.get('/api/timezones', loggedIn, async (_req, res) => {
    res.json({ timezones: await timezones() });
  });
  app.use('/api/business', loggedIn, requireOwner, businessRoutes({ pool, timezones, now }));

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}

function authLimiter(limit: number) {
  return rateLimit({
    windowMs: 15 * 60 * 1000,
    limit,
    standardHeaders: 'draft-8',
    legacyHeaders: false,
    handler: (_req, _res, next) => {
      next(new ApiError(429, 'RATE_LIMITED', 'Too many tries. Please wait a few minutes and try again'));
    },
  });
}
