-- Q8 Update one event's device (single-row update). {val} changes every run.
-- The outline asked for event_type, but ClickHouse cannot update a sorting-key
-- column (error 420, CANNOT_UPDATE_COLUMN), so both databases update device.
UPDATE events SET device = '{val}' WHERE event_id = 500000;
