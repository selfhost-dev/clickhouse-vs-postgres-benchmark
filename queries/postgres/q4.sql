-- Q4 p95 duration_ms by country, last 30 days (exact)
SELECT country, percentile_cont(0.95) WITHIN GROUP (ORDER BY duration_ms) AS p95_ms
FROM events
WHERE ts >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
  AND ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 2 DESC;
