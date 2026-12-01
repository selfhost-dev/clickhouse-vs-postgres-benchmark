-- Q5 Funnel signup -> activate -> purchase, last 30 days, 30-day window from the signup
SELECT countIf(level >= 1) AS signed_up,
       countIf(level >= 2) AS activated,
       countIf(level >= 3) AS purchased
FROM
(
    SELECT user_id,
           windowFunnel(30 * 86400)(ts,
               event_type = 'signup',
               event_type = 'activate',
               event_type = 'purchase') AS level
    FROM events
    WHERE event_type IN ('signup', 'activate', 'purchase')
      AND ts >= toDateTime('2026-12-01 00:00:00', 'UTC') - INTERVAL 30 DAY
      AND ts <  toDateTime('2026-12-01 00:00:00', 'UTC')
    GROUP BY user_id
);
