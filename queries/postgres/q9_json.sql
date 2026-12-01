-- Q9 (SQL translation only) Events per A/B group, read from the JSON column, last 7 days
SELECT properties ->> 'ab' AS ab, count(*) AS events
FROM events
WHERE ts >= timestamptz '2026-12-01 00:00:00+00' - interval '7 days'
  AND ts <  timestamptz '2026-12-01 00:00:00+00'
GROUP BY 1
ORDER BY 1;
