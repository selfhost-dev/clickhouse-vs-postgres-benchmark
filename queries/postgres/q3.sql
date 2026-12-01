-- Q3 Top 10 event types by count, last 7 days
SELECT event_type, count(*) AS events
FROM events
WHERE ts >= timestamptz '2026-12-01 00:00:00+00' - interval '7 days'
  AND ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 2 DESC
LIMIT 10;
