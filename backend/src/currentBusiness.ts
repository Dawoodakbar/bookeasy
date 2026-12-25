import type { RequestHandler, Response } from 'express';
import type { Pool } from 'pg';
import { currentUser } from './auth.js';
import { notFound } from './errors.js';

export interface Business {
  id: string;
  name: string;
  address: string;
  timezone: string;
  currency: string;
}

/** Finds the logged-in owner's business. Queries then use its ID, never one sent by the client. */
export function requireBusiness(pool: Pool): RequestHandler {
  return async (_req, res, next) => {
    const { rows } = await pool.query<Business>(
      'SELECT id, name, address, timezone, currency FROM businesses WHERE owner_id = $1',
      [currentUser(res).id],
    );
    if (!rows[0]) throw notFound();
    res.locals.business = rows[0];
    next();
  };
}

export const currentBusiness = (res: Response): Business => res.locals.business as Business;
