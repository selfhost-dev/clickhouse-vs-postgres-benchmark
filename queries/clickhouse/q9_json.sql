-- Q9 (SQL translation only) Events per A/B group, read from the JSON column, last 7 days
SELECT properties.ab::String AS ab, count() AS events
FROM events
WHERE ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 7 DAY
  AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
GROUP BY ab
ORDER BY ab;
