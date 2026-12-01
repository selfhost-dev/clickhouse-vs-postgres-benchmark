-- Q8a Update one event's device as a mutation (rewrites the parts in the background).
-- The runner times until a SELECT sees the new value. {val} changes every run.
-- event_type cannot be updated here: it is in ORDER BY (error 420, CANNOT_UPDATE_COLUMN).
ALTER TABLE events UPDATE device = '{val}' WHERE event_id = 500000;
