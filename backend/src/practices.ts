import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { IS_BOOKABLE, OFFERS } from './bookable.js';
import type { Database } from './database.js';
import { ApiError } from './errors.js';
import { checkDates, findOffer, listOpenSlots, slotsQuery } from './openSlots.js';
import { idText, parseInput, pathId } from './validation.js';

const MAX_RESULTS = 50;
const CODE = /^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/;

const searchQuery = z.object({
  search: z
    .string('Send search once, as text')
    .trim()
    .max(100, 'Search must be at most 100 characters')
    .regex(/^\P{Cc}*$/u, 'Search contains characters that are not allowed')
    .default(''),
});

const practiceSlotsQuery = z.object({ serviceId: idText, ...slotsQuery.shape });

/** What any logged-in user can see of the practices that can be booked. */
export function practiceRoutes(pool: Pool, now: () => Date): Router {
  const router = Router();

  router.get('/', async (req, res) => {
    const { search } = await parseInput(searchQuery, req.query);
    const words = search.split(/\s+/).filter(Boolean);
    // strpos looks for plain text, so %, _ and \ have no special meaning as they would in LIKE.
    const { rows } = await pool.query(
      `SELECT id, name, address FROM businesses
       WHERE ${IS_BOOKABLE} AND NOT EXISTS (
         SELECT 1 FROM unnest($1::text[]) AS word
         WHERE strpos(lower(name), lower(word)) = 0 AND strpos(lower(address), lower(word)) = 0
       )
       ORDER BY lower(name), name, id LIMIT $2`,
      [words, MAX_RESULTS + 1],
    );
    res.json({ practices: rows.slice(0, MAX_RESULTS), hasMore: rows.length > MAX_RESULTS });
  });

  router.get('/by-code/:code', async (req, res) => {
    const code = req.params.code.toUpperCase();
    if (!CODE.test(code)) throw new ApiError('PRACTICE_NOT_FOUND');
    res.json({ practice: await findPractice(pool, 'code', code) });
  });

  router.get('/:id', async (req, res) => {
    res.json({ practice: await findPractice(pool, 'id', pathId(req.params.id, 'PRACTICE_NOT_FOUND')) });
  });

  router.get('/:id/slots', async (req, res) => {
    const practiceId = pathId(req.params.id, 'PRACTICE_NOT_FOUND');
    const { serviceId, staffId, from, days } = await parseInput(practiceSlotsQuery, req.query, checkDates);
    const offer = await findOffer(pool, practiceId, serviceId, staffId);
    res.json(await listOpenSlots(pool, offer, now(), days, from));
  });

  return router;
}

/** One statement, so services and staff always match each other. */
async function findPractice(db: Database, column: 'id' | 'code', value: string) {
  const { rows } = await db.query(
    `SELECT id, name, address, timezone, currency,
       (SELECT json_agg(json_build_object(
            'id', services.id, 'name', services.name,
            'durationMin', services.duration_min, 'priceCents', services.price_cents
          ) ORDER BY lower(services.name), services.name, services.id)
        FROM services
        WHERE services.id IN (SELECT service_id FROM ${OFFERS} offers WHERE offers.business_id = businesses.id)
       ) AS services,
       (SELECT json_agg(json_build_object(
            'id', staff.id, 'name', staff.name, 'serviceIds', offered.service_ids
          ) ORDER BY lower(staff.name), staff.name, staff.id)
        FROM (
          SELECT staff_id, json_agg(services.id ORDER BY lower(services.name), services.name, services.id) AS service_ids
          FROM ${OFFERS} offers JOIN services ON services.id = offers.service_id
          WHERE offers.business_id = businesses.id
          GROUP BY staff_id
        ) offered JOIN staff ON staff.id = offered.staff_id
       ) AS staff
     FROM businesses WHERE ${column} = $1 AND ${IS_BOOKABLE}`,
    [value],
  );
  if (!rows[0]) throw new ApiError('PRACTICE_NOT_FOUND');
  return rows[0];
}
