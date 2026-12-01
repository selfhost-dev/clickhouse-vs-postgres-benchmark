-- Postgres tables for the 1M and 10M row runs.
-- Times are UTC. Run with: psql -v ON_ERROR_STOP=1 -f schema/postgres/tables.sql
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
);
