-- Q4 p95 duration_ms by country, last 30 days (exact, interpolated like percentile_cont: quantileExactInclusive)
SELECT country, quantileExactInclusive(0.95)(duration_ms) AS p95_ms
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY country
ORDER BY p95_ms DESC;
