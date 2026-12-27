/**
 * The one definition of what customers can book: active staff with working hours, paired with
 * the active services they offer. A practice is bookable when it has at least one such pair.
 * Everything customers see, and the owner's `bookable`, is built from this query.
 */
export const OFFERS = `(
  SELECT staff.business_id, staff.id AS staff_id, services.id AS service_id
  FROM staff
  JOIN staff_services ON staff_services.staff_id = staff.id
  JOIN services ON services.id = staff_services.service_id
  WHERE staff.archived_at IS NULL AND services.archived_at IS NULL
    AND EXISTS (SELECT 1 FROM working_hours WHERE working_hours.staff_id = staff.id)
)`;

/** A true-or-false SQL expression, for queries on the businesses table. */
export const IS_BOOKABLE = `EXISTS (SELECT 1 FROM ${OFFERS} offers WHERE offers.business_id = businesses.id)`;
