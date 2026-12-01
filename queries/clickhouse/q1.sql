-- Q1 Events per day, last 30 days
SELECT toStartOfDay(ts) AS day, count() AS events
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY day
ORDER BY day;
