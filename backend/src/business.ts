import { Router } from 'express';
import { DatabaseError, type Pool } from 'pg';
import { z } from 'zod';
import { currentUser } from './auth.js';
import { currentBusiness, requireBusiness, type Business } from './currentBusiness.js';
import { ApiError, invalidInput, notFound } from './errors.js';
import { scheduleRoutes } from './schedule.js';
import { serviceRoutes } from './services.js';
import { staffRoutes } from './staff.js';
import { nameText, parseBody } from './validation.js';

const businessBody = z.object({
  name: nameText,
  address: z
    .string('Address is required')
    .trim()
    .min(1, 'Address is required')
    .max(200, 'Address must be at most 200 characters')
    .regex(/^(\P{Cc}|[\r\n])*$/u, 'Address contains characters that are not allowed'),
  timezone: z.string('Timezone is required'),
  currency: z.enum(
    ['PKR', 'USD', 'EUR', 'GBP', 'INR', 'AED', 'SAR', 'CAD', 'AUD'],
    'Currency is not supported',
  ),
});

export interface BusinessOptions {
  pool: Pool;
  timezones: () => Promise<string[]>;
  now: () => Date;
}

/** Everything under /api/business. Mount it behind requireUser and requireOwner. */
export function businessRoutes({ pool, timezones, now }: BusinessOptions): Router {
  const router = Router();

  async function readBusiness(body: unknown) {
    const input = parseBody(businessBody, body);
    if (!(await timezones()).includes(input.timezone)) throw invalidInput('Timezone is not supported');
    return input;
  }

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
    const { rows } = await pool.query<Business>(
      `UPDATE businesses SET name = $2, address = $3, timezone = $4, currency = $5 WHERE id = $1
       RETURNING id, name, address, timezone, currency`,
      [currentBusiness(res).id, input.name, input.address, input.timezone, input.currency],
    );
    if (!rows[0]) throw notFound();
    res.json({ business: rows[0] });
  });

  router.use('/services', serviceRoutes(pool));
  router.use('/staff', staffRoutes(pool));
  router.use('/staff/:id', scheduleRoutes(pool, now));
  return router;
}

async function insertBusiness(pool: Pool, ownerId: string, input: Omit<Business, 'id'>): Promise<Business> {
  try {
    const { rows } = await pool.query<Business>(
      `INSERT INTO businesses (owner_id, name, address, timezone, currency) VALUES ($1, $2, $3, $4, $5)
       RETURNING id, name, address, timezone, currency`,
      [ownerId, input.name, input.address, input.timezone, input.currency],
    );
    return rows[0]!;
  } catch (err) {
    // The unique owner_id decides, so two requests at the same moment cannot both succeed.
    if (err instanceof DatabaseError && err.constraint === 'businesses_owner_id_key') {
      throw new ApiError(409, 'BUSINESS_EXISTS', 'You already have a business');
    }
    throw err;
  }
}
