-- Q3 Top 10 event types by count, last 7 days
SELECT event_type, count() AS events
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 7 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY event_type
ORDER BY events DESC
LIMIT 10;
