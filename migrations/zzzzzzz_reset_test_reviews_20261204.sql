-- One-time launch reset. The user identified all reviews up to this cutoff as test data.
-- Do not remove anything submitted after the request, or any tables, QR codes, users or settings.
LOCK TABLE reviews IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE review_browser_registry IN SHARE ROW EXCLUSIVE MODE;
DELETE FROM reviews WHERE created_at <= TIMESTAMPTZ '2026-12-04 11:47:39+02:00';
-- review_products and push_outbox refer to reviews with ON DELETE CASCADE.
-- Rebuild the repeat registry from remaining (real) reviews only.
DELETE FROM review_browser_registry;
INSERT INTO review_browser_registry(browser_hash,first_seen_at,last_seen_at,review_count)
SELECT browser_hash,min(created_at),max(created_at),count(*)::integer
FROM reviews WHERE browser_hash IS NOT NULL GROUP BY browser_hash;
WITH counts AS (
 SELECT id,
 count(*) OVER (PARTITION BY browser_hash ORDER BY created_at RANGE BETWEEN INTERVAL '10 hours' PRECEDING AND CURRENT ROW) AS n10,
 count(*) OVER (PARTITION BY browser_hash ORDER BY created_at RANGE BETWEEN INTERVAL '48 hours' PRECEDING AND CURRENT ROW) AS n48,
 row_number() OVER (PARTITION BY browser_hash ORDER BY created_at,id) AS lifetime
 FROM reviews WHERE browser_hash IS NOT NULL
)
UPDATE reviews r SET suspected_repeat=(c.n10>=2 OR c.n48>=3 OR c.lifetime>=2),
 suspicion_reason=NULLIF(concat_ws('; ',
 CASE WHEN c.n10>=2 THEN c.n10 || ' оценки от един браузър за 10 часа' END,
 CASE WHEN c.n48>=3 THEN c.n48 || ' оценки от един браузър за 48 часа' END,
 CASE WHEN c.lifetime>=2 THEN 'Оценка №' || c.lifetime || ' от този браузър (история за целия период)' END
 ),'')
FROM counts c WHERE r.id=c.id;
