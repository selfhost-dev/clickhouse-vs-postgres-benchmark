-- Postgres tables for the 100M row run: events partitioned by month on ts.
-- The data covers 2026-09-02 to 2026-11-30 (UTC), so four monthly partitions hold it.
SET timezone = 'UTC';

DROP MATERIALIZED VIEW IF EXISTS daily_rollup;
DROP TABLE IF EXISTS events;
DROP TABLE IF EXISTS users;

CREATE TABLE users (
    user_id    bigint PRIMARY KEY,
    plan       text        NOT NULL,
    country    text        NOT NULL,
    created_at timestamptz NOT NULL
);

CREATE TABLE events (
    event_id    bigint      NOT NULL,
    ts          timestamptz NOT NULL,
    user_id     bigint      NOT NULL,
    event_type  text        NOT NULL,
    country     text        NOT NULL,
    device      text        NOT NULL,
    duration_ms integer     NOT NULL,
    revenue     numeric(12,2),
    properties  jsonb       NOT NULL
) PARTITION BY RANGE (ts);

CREATE TABLE events_2026_09 PARTITION OF events FOR VALUES FROM ('2026-09-01') TO ('2026-10-01');
CREATE TABLE events_2026_10 PARTITION OF events FOR VALUES FROM ('2026-10-01') TO ('2026-11-01');
CREATE TABLE events_2026_11 PARTITION OF events FOR VALUES FROM ('2026-11-01') TO ('2026-12-01');
CREATE TABLE events_2026_12 PARTITION OF events FOR VALUES FROM ('2026-12-01') TO ('2027-01-01');
