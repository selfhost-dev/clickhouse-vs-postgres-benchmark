-- Q5 Funnel signup -> activate -> purchase, last 30 days.
-- Each step must come after the one before it, and within 30 days of the user's
-- first signup in the window (the same rule as ClickHouse's windowFunnel).
WITH s AS (
    SELECT user_id, min(ts) AS t1
    FROM events
    WHERE event_type = 'signup'
      AND ts >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
      AND ts <  timestamptz '2026-12-01 00:00:00+00'
    GROUP BY user_id
), a AS (
    SELECT s.user_id, s.t1, min(e.ts) AS t2
    FROM s
    JOIN events e ON e.user_id = s.user_id
    WHERE e.event_type = 'activate'
      AND e.ts > s.t1 AND e.ts <= s.t1 + interval '30 days'
      AND e.ts < timestamptz '2026-12-01 00:00:00+00'
    GROUP BY s.user_id, s.t1
), p AS (
    SELECT a.user_id
    FROM a
    JOIN events e ON e.user_id = a.user_id
    WHERE e.event_type = 'purchase'
      AND e.ts > a.t2 AND e.ts <= a.t1 + interval '30 days'
      AND e.ts < timestamptz '2026-12-01 00:00:00+00'
    GROUP BY a.user_id
)
SELECT (SELECT count(*) FROM s) AS signed_up,
       (SELECT count(*) FROM a) AS activated,
       (SELECT count(*) FROM p) AS purchased;
