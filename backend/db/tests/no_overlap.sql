-- Checks the double-booking rule, then undoes everything it added.
BEGIN;
DO $$
DECLARE o uuid; b uuid; s1 uuid; s2 uuid; v uuid; a uuid; blocked boolean := false;
BEGIN
  INSERT INTO users(name,email,password_hash,role) VALUES ('Owner','owner@example.test','x','owner') RETURNING id INTO o;
  INSERT INTO businesses(owner_id,name,address,timezone,currency) VALUES (o,'Test Dental','1 Test St','Europe/London','GBP') RETURNING id INTO b;
  INSERT INTO staff(business_id,name) VALUES (b,'Dr. Sara') RETURNING id INTO s1;
  INSERT INTO staff(business_id,name) VALUES (b,'Dr. Lee') RETURNING id INTO s2;
  INSERT INTO services(business_id,name,duration_min,price_cents) VALUES (b,'Cleaning',30,5000) RETURNING id INTO v;
  INSERT INTO appointments(guest_name,staff_id,service_id,price_cents,currency,starts_at,ends_at)
    VALUES ('A',s1,v,5000,'GBP','2027-01-12 10:00Z','2027-01-12 10:30Z') RETURNING id INTO a;
  BEGIN
    INSERT INTO appointments(guest_name,staff_id,service_id,price_cents,currency,starts_at,ends_at)
      VALUES ('B',s1,v,5000,'GBP','2027-01-12 10:15Z','2027-01-12 10:45Z');
  EXCEPTION WHEN exclusion_violation THEN blocked := true;
  END;
  IF NOT blocked THEN RAISE EXCEPTION 'FAIL: overlapping booking was allowed'; END IF;
  -- Back-to-back, and same time with someone else, must both work.
  INSERT INTO appointments(guest_name,staff_id,service_id,price_cents,currency,starts_at,ends_at) VALUES
    ('C',s1,v,5000,'GBP','2027-01-12 10:30Z','2027-01-12 11:00Z'),
    ('D',s2,v,5000,'GBP','2027-01-12 10:00Z','2027-01-12 10:30Z');
  -- Cancelling frees the slot.
  UPDATE appointments SET status='cancelled' WHERE id=a;
  INSERT INTO appointments(guest_name,staff_id,service_id,price_cents,currency,starts_at,ends_at)
    VALUES ('E',s1,v,5000,'GBP','2027-01-12 10:00Z','2027-01-12 10:30Z');
  RAISE NOTICE 'PASS: double-booking rule works';
END $$;
ROLLBACK;
