-- Q1 Events per day, last 30 days
SELECT date_trunc('day', ts) AS day, count(*) AS events
FROM events
WHERE ts >= timestamptz '2026-12-01 00:00:00+00' - interval '30 days'
  AND ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 1;
