-- Removed staff and services are kept, so old appointments still make sense.
ALTER TABLE staff ADD archived_at timestamptz;
ALTER TABLE services ADD archived_at timestamptz;

-- Days off become whole local dates, both included. Nothing has written to this table yet;
-- if that is ever untrue, stop instead of losing the rows.
LOCK TABLE time_off IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM time_off) THEN
    RAISE EXCEPTION 'time_off is not empty: convert its rows to dates before running this migration';
  END IF;
END $$;

-- Dropping the columns also drops their check and index.
ALTER TABLE time_off
  DROP COLUMN starts_at,
  DROP COLUMN ends_at,
  ADD start_date date NOT NULL,
  ADD end_date date NOT NULL,
  ADD CHECK (end_date >= start_date);
CREATE INDEX ON time_off (staff_id, end_date);
