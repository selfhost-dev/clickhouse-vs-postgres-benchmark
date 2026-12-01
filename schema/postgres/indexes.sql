-- Indexes, built after the load (faster than loading into indexed tables).
-- On the partitioned table, each index is made on every partition.
--   events_event_id : finds one event for the single-row update (query 8)
--   events_user_ts  : one user's latest events (query 7); also serves user_id lookups
--   events_ts_brin  : time-range scans (queries 1-6); tiny, because rows arrive in time order
CREATE INDEX events_event_id ON events (event_id);
CREATE INDEX events_user_ts  ON events (user_id, ts DESC);
CREATE INDEX events_ts_brin  ON events USING brin (ts);
VACUUM (ANALYZE) users;
VACUUM (ANALYZE) events;   -- also sets the visibility map, so index-only scans work
