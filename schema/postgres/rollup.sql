-- One materialized view: events and distinct users per day and event type.
-- Query 1 has a second form that reads it (queries/postgres/q1_rollup.sql).
DROP MATERIALIZED VIEW IF EXISTS daily_rollup;
CREATE MATERIALIZED VIEW daily_rollup AS
SELECT date_trunc('day', ts) AS day,
       event_type,
       count(*)                AS events,
       count(DISTINCT user_id) AS users
FROM events
GROUP BY 1, 2;
CREATE UNIQUE INDEX daily_rollup_key ON daily_rollup (day, event_type);
ANALYZE daily_rollup;
