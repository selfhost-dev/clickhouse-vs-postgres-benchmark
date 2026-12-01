-- Q1 (rollup form) Events per day, last 30 days, read from the materialized view
SELECT day, sum(events) AS events
FROM daily_rollup
WHERE day >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
  AND day <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 1;
