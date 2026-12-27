import type { RequestHandler, Response } from 'express';
import type { Pool } from 'pg';
import { currentUser } from './auth.js';
import { IS_BOOKABLE } from './bookable.js';
import { ApiError } from './errors.js';

export interface Business {
  id: string;
  name: string;
  address: string;
  timezone: string;
  currency: string;
  /** Permanent; customers can type it to find the practice. */
  code: string;
  /** Whether customers can find it yet. */
  bookable: boolean;
}

/** For SELECT and RETURNING on the businesses table. */
export const BUSINESS_COLUMNS = `id, name, address, timezone, currency, code, ${IS_BOOKABLE} AS bookable`;

/** Finds the logged-in owner's business. Queries then use its ID, never one sent by the client. */
export function requireBusiness(pool: Pool): RequestHandler {
  return async (_req, res, next) => {
    const { rows } = await pool.query<Business>(
      `SELECT ${BUSINESS_COLUMNS} FROM businesses WHERE owner_id = $1`,
      [currentUser(res).id],
    );
    if (!rows[0]) throw new ApiError('BUSINESS_NOT_SET_UP');
    res.locals.business = rows[0];
    next();
  };
}

export const currentBusiness = (res: Response): Business => res.locals.business as Business;
