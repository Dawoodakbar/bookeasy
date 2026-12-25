import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentBusiness } from './currentBusiness.js';
import { changeBusiness } from './database.js';
import { notFound } from './errors.js';
import { nameText, parseBody, pathId } from './validation.js';

interface Service {
  id: string;
  name: string;
  durationMin: number;
  priceCents: number;
}

const DURATION = 'Duration must be 5 to 480 minutes, in steps of 5';
const PRICE = 'Price must be a whole number from 0 to 100000000';

const serviceBody = z.object({
  name: nameText,
  durationMin: z.int(DURATION).min(5, DURATION).max(480, DURATION).multipleOf(5, DURATION),
  priceCents: z.int(PRICE).min(0, PRICE).max(100_000_000, PRICE),
});

const COLUMNS = 'id, name, duration_min AS "durationMin", price_cents AS "priceCents"';

export function serviceRoutes(pool: Pool): Router {
  const router = Router();

  router.get('/', async (_req, res) => {
    const { rows } = await pool.query<Service>(
      `SELECT ${COLUMNS} FROM services WHERE business_id = $1 AND archived_at IS NULL
       ORDER BY lower(name), name, id`,
      [currentBusiness(res).id],
    );
    res.json({ services: rows });
  });

  router.post('/', async (req, res) => {
    const input = parseBody(serviceBody, req.body);
    const { rows } = await pool.query<Service>(
      `INSERT INTO services (business_id, name, duration_min, price_cents) VALUES ($1, $2, $3, $4)
       RETURNING ${COLUMNS}`,
      [currentBusiness(res).id, input.name, input.durationMin, input.priceCents],
    );
    res.status(201).json({ service: rows[0] });
  });

  router.put('/:id', async (req, res) => {
    const id = pathId(req.params.id);
    const input = parseBody(serviceBody, req.body);
    const { rows } = await pool.query<Service>(
      `UPDATE services SET name = $3, duration_min = $4, price_cents = $5
       WHERE id = $1 AND business_id = $2 AND archived_at IS NULL
       RETURNING ${COLUMNS}`,
      [id, currentBusiness(res).id, input.name, input.durationMin, input.priceCents],
    );
    if (!rows[0]) throw notFound();
    res.json({ service: rows[0] });
  });

  router.delete('/:id', async (req, res) => {
    const id = pathId(req.params.id);
    const businessId = currentBusiness(res).id;
    // Takes turns with saving staff, so a service cannot be assigned while it is being archived.
    await changeBusiness(pool, businessId, async (db) => {
      const { rowCount } = await db.query(
        `UPDATE services SET archived_at = now()
         WHERE id = $1 AND business_id = $2 AND archived_at IS NULL`,
        [id, businessId],
      );
      if (!rowCount) throw notFound();
    });
    res.status(204).end();
  });

  return router;
}
