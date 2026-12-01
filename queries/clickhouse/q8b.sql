-- Q8b Update one event's device as a lightweight update (writes a patch part).
-- Runs on events_lwu, the copy with the two block-column settings. {val} changes every run.
UPDATE events_lwu SET device = '{val}' WHERE event_id = 500000;
