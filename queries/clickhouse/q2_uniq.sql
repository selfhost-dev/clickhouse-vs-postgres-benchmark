-- Q2 (approximate form) Daily active users with uniq, to measure its error against uniqExact
SELECT toStartOfDay(ts) AS day, uniq(user_id) AS dau
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY day
ORDER BY day;
