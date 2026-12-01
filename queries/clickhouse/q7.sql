-- Q7 One user's last 50 events (point lookup)
SELECT event_id, ts, event_type, country, device, duration_ms
FROM events
WHERE user_id = 1000
ORDER BY ts DESC
LIMIT 50;
