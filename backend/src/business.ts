import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentUser } from './auth.js';
import { calendarRoutes } from './calendar.js';
import { BUSINESS_COLUMNS, currentBusiness, requireBusiness, type Business } from './currentBusiness.js';
import { brokenRule, inTransaction, lockUser, write } from './database.js';
import { ApiError, type Fields } from './errors.js';
import { scheduleRoutes } from './schedule.js';
import { serviceRoutes } from './services.js';
import { staffRoutes } from './staff.js';
import { statsRoutes } from './stats.js';
import { currency, nameText, parseInput } from './validation.js';

const businessBody = z.object({
  name: nameText,
  address: z
    .string('Address is required')
    .trim()
    .min(1, 'Address is required')
    .max(200, 'Address must be at most 200 characters')
    .regex(/^(\P{Cc}|[\r\n])*$/u, 'Address contains characters that are not allowed'),
  timezone: z.string('Timezone is required'),
  currency,
});

export interface BusinessOptions {
  pool: Pool;
  timezones: () => Promise<string[]>;
  now: () => Date;
}

/** Everything under /api/business. Mount it behind requireUser and requireOwner. */
export function businessRoutes({ pool, timezones, now }: BusinessOptions): Router {
  const router = Router();

  const readBusiness = (body: unknown) =>
    parseInput(businessBody, body, async ({ timezone }): Promise<Fields> =>
      timezone === undefined || (await timezones()).includes(timezone) ? {} : { timezone: 'Timezone is not supported' },
    );

  router.post('/', async (req, res) => {
    const business = await insertBusiness(pool, currentUser(res).id, await readBusiness(req.body));
    res.status(201).json({ business });
  });

  // Every path below needs an existing business.
  router.use(requireBusiness(pool));

  router.get('/', (_req, res) => {
    res.json({ business: currentBusiness(res) });
  });

  router.put('/', async (req, res) => {
    const input = await readBusiness(req.body);
    const { rows } = await write<Business>(
      pool,
      `UPDATE businesses SET name = $2, address = $3, timezone = $4, currency = $5 WHERE id = $1
       RETURNING ${BUSINESS_COLUMNS}`,
      [currentBusiness(res).id, input.name, input.address, input.timezone, input.currency],
    );
    if (!rows[0]) throw new ApiError('BUSINESS_NOT_SET_UP');
    res.json({ business: rows[0] });
  });

  router.use('/', calendarRoutes(pool, now));
  router.use('/stats', statsRoutes(pool, now));
  router.use('/services', serviceRoutes(pool, now));
  router.use('/staff', staffRoutes(pool, now));
  router.use('/staff/:id', scheduleRoutes(pool, now));
  return router;
}

type BusinessInput = z.infer<typeof businessBody>;

const CODE_TRIES = 5;

async function insertBusiness(pool: Pool, ownerId: string, input: BusinessInput, triesLeft = CODE_TRIES): Promise<Business> {
  try {
    // The database fills in a random code.
    return await inTransaction(pool, async (db) => {
      await lockUser(db, ownerId); // An account that is being deleted must not leave a practice behind.
      const { rows } = await db.query<Business>(
        `INSERT INTO businesses (owner_id, name, address, timezone, currency) VALUES ($1, $2, $3, $4, $5)
         RETURNING ${BUSINESS_COLUMNS}`,
        [ownerId, input.name, input.address, input.timezone, input.currency],
      );
      return rows[0]!;
    });
  } catch (err) {
    // Another business has the same code: try again with a new one. (A second business for this
    // owner breaks a different rule, which RULE_ERRORS turns into BUSINESS_EXISTS.)
    if (brokenRule(err) === 'businesses_code_key' && triesLeft > 1) {
      return insertBusiness(pool, ownerId, input, triesLeft - 1);
    }
    throw err;
  }
}
