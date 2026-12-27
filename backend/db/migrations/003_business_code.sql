-- A permanent code that a dentist can share. It leaves out 0, 1, I, L and O, which look alike.
-- The database makes it, so every insert gets one; UNIQUE refuses the rare repeat.
CREATE FUNCTION new_business_code() RETURNS text LANGUAGE sql VOLATILE AS $$
  SELECT string_agg(substr('23456789ABCDEFGHJKMNPQRSTUVWXYZ', 1 + floor(random() * 31)::int, 1), '')
  FROM generate_series(1, 6)
$$;

ALTER TABLE businesses
  ADD code text,
  ADD CONSTRAINT businesses_code_key UNIQUE (code),
  ADD CONSTRAINT businesses_code_check CHECK (code ~ '^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$');

DO $$
DECLARE business record; new_code text;
BEGIN
  FOR business IN SELECT id FROM businesses LOOP
    LOOP
      new_code := new_business_code();
      EXIT WHEN NOT EXISTS (SELECT 1 FROM businesses WHERE code = new_code);
    END LOOP;
    UPDATE businesses SET code = new_code WHERE id = business.id;
  END LOOP;
END $$;

ALTER TABLE businesses
  ALTER code SET DEFAULT new_business_code(),
  ALTER code SET NOT NULL;
