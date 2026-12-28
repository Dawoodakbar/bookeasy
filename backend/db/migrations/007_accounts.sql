-- Appointment emails only go to addresses whose owner has typed a code that was sent there.
ALTER TABLE users ADD email_confirmed_at timestamptz;

-- Login tokens hold this number. Raising it ends all of them at once.
ALTER TABLE users ADD session_version integer NOT NULL DEFAULT 1;

-- A deleted account keeps its row without personal data, because appointments point to it.
ALTER TABLE users ADD deleted_at timestamptz;
ALTER TABLE users ALTER email DROP NOT NULL, ALTER password_hash DROP NOT NULL;
ALTER TABLE users ADD CONSTRAINT users_deleted_is_empty CHECK (
  CASE WHEN deleted_at IS NULL THEN email IS NOT NULL AND password_hash IS NOT NULL
  ELSE email IS NULL AND password_hash IS NULL AND email_confirmed_at IS NULL END
);

-- Codes sent by email. The code itself is not here: the server works it out from the ID and a
-- secret, so reading the database is not enough to get into an account.
CREATE TABLE account_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  purpose text NOT NULL CHECK (purpose IN ('confirm_email', 'reset_password')),
  wrong_tries integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL
);
CREATE INDEX ON account_codes (user_id, purpose, created_at);

-- An email is about an appointment or carries a code.
ALTER TABLE emails ADD code_id uuid REFERENCES account_codes(id) ON DELETE CASCADE;
ALTER TABLE emails ALTER appointment_id DROP NOT NULL, ALTER starts_at DROP NOT NULL;
ALTER TABLE emails DROP CONSTRAINT emails_kind_check;
ALTER TABLE emails ADD CONSTRAINT emails_kind_check CHECK (
  CASE WHEN kind IN ('confirm_email', 'reset_password')
    THEN code_id IS NOT NULL AND appointment_id IS NULL AND starts_at IS NULL
  WHEN kind IN ('reminder_24h', 'reminder_2h', 'moved', 'cancelled')
    THEN code_id IS NULL AND appointment_id IS NOT NULL AND starts_at IS NOT NULL
  ELSE false END
);
CREATE INDEX ON emails (code_id);
