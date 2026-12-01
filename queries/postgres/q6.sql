-- Q6 Revenue by day and plan, last 30 days (join to the app's users table)
SELECT date_trunc('day', e.ts) AS day, u.plan, sum(e.revenue) AS revenue
FROM events e
JOIN users u ON u.user_id = e.user_id
WHERE e.event_type = 'purchase'
  AND e.ts >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
  AND e.ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1, 2
ORDER BY 1, 2;
