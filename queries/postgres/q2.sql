-- Q2 Daily active users, last 30 days (exact)
SELECT date_trunc('day', ts) AS day, count(DISTINCT user_id) AS dau
FROM events
WHERE ts >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
  AND ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 1;
