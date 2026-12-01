-- Q2 Daily active users, last 30 days (exact: uniqExact)
SELECT toStartOfDay(ts) AS day, uniqExact(user_id) AS dau
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY day
ORDER BY day;
