-- What was agreed when booking; later changes to the service or the practice do not touch it.
-- request_id is made by the app once per booking, so sending it twice never books twice.
ALTER TABLE appointments
  ADD price_cents integer CHECK (price_cents >= 0),
  ADD currency char(3),
  ADD request_id uuid,
  -- Rows without a customer (guests) or without a request ID never clash.
  ADD CONSTRAINT appointments_request_key UNIQUE (customer_id, request_id);

-- Existing appointments get today's price, the best guess there is.
UPDATE appointments SET price_cents = services.price_cents, currency = businesses.currency
FROM services JOIN businesses ON businesses.id = services.business_id
WHERE services.id = appointments.service_id;

ALTER TABLE appointments
  ALTER price_cents SET NOT NULL,
  ALTER currency SET NOT NULL;

-- For "does this service still have upcoming appointments?"
CREATE INDEX ON appointments (service_id) WHERE status = 'booked';
