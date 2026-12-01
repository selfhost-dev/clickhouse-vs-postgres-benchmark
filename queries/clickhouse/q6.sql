-- Q6 Revenue by day and plan, last 30 days (join to a copy of the app's users table)
SELECT toStartOfDay(e.ts) AS day, u.plan, sum(e.revenue) AS revenue
FROM events AS e
INNER JOIN users AS u ON u.user_id = e.user_id
WHERE e.event_type = 'purchase'
  AND e.ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
  AND e.ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY day, u.plan
ORDER BY day, u.plan;
