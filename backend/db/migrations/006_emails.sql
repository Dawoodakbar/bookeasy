-- Emails about appointments. A row is saved together with the change it is about, and sent
-- later, so a mail server that is off never stops a booking. It holds no names or addresses.
CREATE TABLE emails (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  appointment_id uuid NOT NULL REFERENCES appointments(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('reminder_24h', 'reminder_2h', 'moved', 'cancelled')),
  -- The start it is about. If the appointment has another start by now, the email is outdated.
  starts_at timestamptz NOT NULL,
  -- What the customer knew before a move.
  old_starts_at timestamptz,
  old_staff_id uuid REFERENCES staff(id),
  status text NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'sending', 'sent', 'failed')),
  tries integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL,
  next_try_at timestamptz NOT NULL,
  -- From then on it is of no use any more.
  expires_at timestamptz NOT NULL,
  CHECK ((kind = 'moved') = (old_starts_at IS NOT NULL AND old_staff_id IS NOT NULL))
);
-- Never the same reminder twice, whatever happens.
CREATE UNIQUE INDEX emails_reminder_once ON emails (appointment_id, kind, starts_at)
  WHERE kind IN ('reminder_24h', 'reminder_2h');
CREATE INDEX ON emails (appointment_id, created_at);
CREATE INDEX ON emails (next_try_at) WHERE status IN ('waiting', 'sending');

-- When the customer or the owner chose this time. Somebody who books for this afternoon does
-- not need a reminder a minute later.
ALTER TABLE appointments ADD time_set_at timestamptz NOT NULL DEFAULT now();
-- To find those that start soon.
CREATE INDEX ON appointments (starts_at) WHERE status = 'booked';
