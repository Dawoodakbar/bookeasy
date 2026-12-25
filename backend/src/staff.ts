import { Router } from 'express';
import type { Pool } from 'pg';
import { z } from 'zod';
import { currentBusiness } from './currentBusiness.js';
import { changeBusiness, type Database } from './database.js';
import { invalidInput, notFound } from './errors.js';
import { idText, nameText, parseBody, pathId } from './validation.js';

interface StaffMember {
  id: string;
  name: string;
  serviceIds: string[];
}

const staffBody = z.object({
  name: nameText,
  serviceIds: z
    .array(idText, 'serviceIds must be a list')
    .max(100, 'Choose at most 100 services')
    .refine((ids) => new Set(ids).size === ids.length, 'The same service is listed twice'),
});

export function staffRoutes(pool: Pool): Router {
  const router = Router();

  router.get('/', async (_req, res) => {
    res.json({ staff: await listStaff(pool, currentBusiness(res).id) });
  });

  router.post('/', async (req, res) => {
    const input = parseBody(staffBody, req.body);
    const businessId = currentBusiness(res).id;
    const staffMember = await changeBusiness(pool, businessId, async (db) => {
      const { rows } = await db.query<{ id: string }>(
        'INSERT INTO staff (business_id, name) VALUES ($1, $2) RETURNING id',
        [businessId, input.name],
      );
      return saveServices(db, businessId, rows[0]!.id, input.serviceIds);
    });
    res.status(201).json({ staffMember });
  });

  router.put('/:id', async (req, res) => {
    const id = pathId(req.params.id);
    const input = parseBody(staffBody, req.body);
    const businessId = currentBusiness(res).id;
    const staffMember = await changeBusiness(pool, businessId, async (db) => {
      const { rowCount } = await db.query(
        'UPDATE staff SET name = $3 WHERE id = $1 AND business_id = $2 AND archived_at IS NULL',
        [id, businessId, input.name],
      );
      if (!rowCount) throw notFound();
      return saveServices(db, businessId, id, input.serviceIds);
    });
    res.json({ staffMember });
  });

  router.delete('/:id', async (req, res) => {
    const { rowCount } = await pool.query(
      `UPDATE staff SET archived_at = now()
       WHERE id = $1 AND business_id = $2 AND archived_at IS NULL`,
      [pathId(req.params.id), currentBusiness(res).id],
    );
    if (!rowCount) throw notFound();
    res.status(204).end();
  });

  return router;
}

/** Throws 404 unless this is an active staff member of this business. */
export async function requireStaff(db: Database, businessId: string, staffId: string): Promise<void> {
  const { rowCount } = await db.query(
    'SELECT 1 FROM staff WHERE id = $1 AND business_id = $2 AND archived_at IS NULL',
    [staffId, businessId],
  );
  if (!rowCount) throw notFound();
}

/** Replaces the services of a staff member. Only call inside changeBusiness. */
async function saveServices(
  db: Database,
  businessId: string,
  staffId: string,
  serviceIds: string[],
): Promise<StaffMember> {
  await db.query('DELETE FROM staff_services WHERE staff_id = $1', [staffId]);
  const { rowCount } = await db.query(
    `INSERT INTO staff_services (staff_id, service_id)
     SELECT $1, id FROM services
     WHERE id = ANY($2::uuid[]) AND business_id = $3 AND archived_at IS NULL`,
    [staffId, serviceIds, businessId],
  );
  if (rowCount !== serviceIds.length) throw invalidInput('A chosen service does not exist');
  return (await listStaff(db, businessId, staffId))[0]!;
}

async function listStaff(db: Database, businessId: string, staffId?: string): Promise<StaffMember[]> {
  const { rows } = await db.query<StaffMember>(
    `SELECT staff.id, staff.name,
       ARRAY(
         SELECT services.id FROM staff_services
         JOIN services ON services.id = staff_services.service_id
         WHERE staff_services.staff_id = staff.id AND services.archived_at IS NULL
         ORDER BY lower(services.name), services.name, services.id
       ) AS "serviceIds"
     FROM staff
     WHERE business_id = $1 AND archived_at IS NULL AND ($2::uuid IS NULL OR id = $2)
     ORDER BY lower(name), name, id`,
    [businessId, staffId ?? null],
  );
  return rows;
}
