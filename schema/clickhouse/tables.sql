-- ClickHouse tables. Run each statement with clickhouse-client --multiquery.
--
-- ORDER BY (event_type, ts): most dashboard queries filter on a time range and
-- many group or filter by event_type. With event_type first, a query for one
-- type (the funnel, top types) reads only that type's granules; ts second keeps
-- time ranges inside each type contiguous. user_id lookups (query 7) cannot use
-- this key, so a bloom_filter skip index on user_id helps them.
DROP TABLE IF EXISTS events;
DROP TABLE IF EXISTS events_lwu;
DROP TABLE IF EXISTS users;

CREATE TABLE users
(
    user_id    UInt64,
    plan       LowCardinality(String),
    country    LowCardinality(String),
    created_at DateTime('UTC')
)
ENGINE = MergeTree
ORDER BY user_id;

CREATE TABLE events
(
    event_id    UInt64,
    ts          DateTime('UTC'),
    user_id     UInt64,
    event_type  LowCardinality(String),
    country     LowCardinality(String),
    device      LowCardinality(String),
    duration_ms UInt32,
    revenue     Nullable(Decimal(12, 2)),
    properties  JSON,
    INDEX idx_user_id user_id TYPE bloom_filter GRANULARITY 4
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (event_type, ts);

-- A copy for the lightweight UPDATE test only (query 8b). Lightweight updates
-- need these two table settings, which are off by default. Queries 1-7 never
-- read this table, so the extra columns do not change their numbers.
CREATE TABLE events_lwu AS events
ENGINE = MergeTree
PARTITION BY toYYYYMM(ts)
ORDER BY (event_type, ts)
SETTINGS enable_block_number_column = 1, enable_block_offset_column = 1;
