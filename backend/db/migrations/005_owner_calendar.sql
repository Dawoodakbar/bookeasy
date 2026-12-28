-- The owner's week lists everyone's appointments, cancelled ones included. The no_overlap
-- index cannot help there, because it leaves the cancelled ones out.
CREATE INDEX ON appointments (staff_id, starts_at);

-- To find out whether the owner sent the same booking before. It is not unique, because the
-- same ID at another practice means nothing; bookings at one practice already take turns.
CREATE INDEX ON appointments (request_id) WHERE customer_id IS NULL;
