/* ======================================================================
   CART ABANDONMENT PATTERN ANALYSIS  |  PostgreSQL
   Data   : REES46 multi-category store events, Oct-Nov 2019 (UTC)
   Input  : cleaned CSVs produced by the Pandas notebook
   Tables : events -> session_product -> funnel_summary (used by Power BI)

   Contents
     1. Table setup            5. Core funnel metrics
     2. Data validation        6. Abandoned value
     3. Funnel logic test      7. Segmentation
     4. Session-product table  8. Power BI summary table
   ====================================================================== */

-- ======================================================================
-- 1. TABLE SETUP
-- ======================================================================
-- One row per event. Column order matches the cleaned CSV.
-- After creating the table, import 2019-Oct-clean.csv and then
-- 2019-Nov-clean.csv using pgAdmin's Import/Export Data tool (CSV, header on).
CREATE TABLE events (
event_time timestamptz,
event_type text,
product_id int,
category_id bigint,
category_code text,
brand text,
price numeric(10,2),
user_id int,
user_session UUID,
category_main text,
category_sub text,
hour smallint,
weekday text
);

-- ======================================================================
-- 2. DATA VALIDATION
-- ======================================================================
-- Preview a few rows.
SELECT * FROM events LIMIT 10;

-- Row count. Expected: 109,563,336 (matches the Pandas cleaning log).
SELECT
COUNT(*)
FROM EVENTS;

-- Table size on disk (about 15 GB).
SELECT pg_size_pretty(pg_total_relation_size('events'));

-- Events by type: view 104,079,641 | cart 3,823,992 | purchase 1,659,703
SELECT 
EVENT_TYPE,
COUNT(EVENT_TYPE)
FROM EVENTS
GROUP BY EVENT_TYPE;

-- Work in UTC so that dates and hours are not shifted to local time.
SET timezone = 'UTC';

-- Date range: 1 Oct 2019 to 30 Nov 2019.
SELECT
MIN(EVENT_TIME) AS FIRST_EVENT ,
MAX(EVENT_TIME) AS LAST_EVENT
FROM EVENTS;

-- ======================================================================
-- 3. FUNNEL LOGIC TEST (one day)
-- ======================================================================
-- One row per session and product, with 1/0 flags.
-- HAVING keeps carted items only, to check that the flags behave correctly.
SELECT
    user_session,
    product_id,
    MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
    MAX(CASE WHEN EVENT_TYPE = 'cart'THEN 1 ELSE 0 END) AS carted,
    MAX(CASE WHEN EVENT_TYPE = 'purchase' THEN 1 ELSE 0 END) AS purchased,
    MAX(price) AS price,
    MAX(CATEGORY_MAIN) AS category_main,
    MAX(BRAND) AS brand,
    MIN(EVENT_TIME) AS first_event_time
FROM events
WHERE event_time >= '2019-10-02'
  AND EVENT_TIME < '2019-10-03'
GROUP BY user_session, product_id
HAVING MAX(CASE WHEN event_type = 'cart' THEN 1 ELSE 0 END) = 1
LIMIT 100;

-- ======================================================================
-- 4. SESSION-PRODUCT TABLE
-- ======================================================================
-- Give the large GROUP BY more memory.
SET work_mem = '256MB';

-- Collapses the event log to one row per session + product.
-- Abandoned = carted = 1 AND purchased = 0 in the same session.
-- Note: the flags do not check the order of events.
CREATE TABLE session_product AS (
SELECT
    user_session,
    product_id,
    MAX(CASE WHEN event_type = 'view' THEN 1 ELSE 0 END) AS viewed,
    MAX(CASE WHEN EVENT_TYPE = 'cart'THEN 1 ELSE 0 END) AS carted,
    MAX(CASE WHEN EVENT_TYPE = 'purchase' THEN 1 ELSE 0 END) AS purchased,
    MAX(price) AS price,
    MAX(CATEGORY_MAIN) AS category_main,
    MAX(BRAND) AS brand,
    MIN(EVENT_TIME) AS first_event_time
FROM events
GROUP BY user_session, product_id
);

-- Row count: 69,564,120
SELECT 
COUNT(*)
FROM session_product;

-- Table size: about 6.4 GB
SELECT pg_size_pretty(pg_total_relation_size('session_product'));

-- ======================================================================
-- 5. CORE FUNNEL METRICS
-- ======================================================================
-- View-to-cart 3.84% | Cart-to-purchase 38.01% | Abandonment 61.99%
-- 34.25% of purchased items have no cart event.
SELECT
    COUNT(*) FILTER (WHERE viewed = 1) AS viewed_items,
    COUNT(*) FILTER (WHERE viewed = 1 AND carted = 1) AS viewed_and_carted,
    COUNT(*) FILTER (WHERE carted = 1) AS carted_items,
    COUNT(*) FILTER (WHERE carted = 1 and purchased = 1) AS carted_and_purchased,
    COUNT(*) FILTER (WHERE carted = 1 and purchased = 0) AS abandoned_items,
    COUNT(*) FILTER (WHERE purchased = 1 and carted = 0) AS purchased_without_cart
FROM session_product;

-- ======================================================================
-- 6. ABANDONED VALUE
-- ======================================================================
-- About USD 489.8 million, or INR 4,548 crore.
-- Rate: INR 92.86 per USD (Google, 25 Dec 2026). One unit per item assumed,
-- so this is an estimate and not confirmed lost revenue.
SELECT
SUM(PRICE) AS LOST_REVENUE_USD,
ROUND((SUM(PRICE)*92.86),2) AS LOST_REVENUE_inr
FROM SESSION_PRODUCT 
WHERE CARTED = 1 AND PURCHASED = 0;

-- ======================================================================
-- 7. SEGMENTATION
-- ======================================================================
-- 7a. Category
-- Electronics holds about 71% of abandoned value (rate 56.73%).
SELECT 
CATEGORY_MAIN,
COUNT(*) FILTER (WHERE CARTED = 1) AS CARTED_ITEMS,
COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0) AS ABANDONED_ITEMS,
ROUND(((SUM(PRICE) FILTER (WHERE CARTED = 1 AND PURCHASED = 0))*92.86),2) AS ABANDONED_VALUE_INR,
ROUND(100.0*(COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0)) / NULLIF((COUNT(*) FILTER (WHERE CARTED = 1)), 0), 2) AS ABANDONMENT_RATE_PCT
FROM SESSION_PRODUCT
GROUP BY CATEGORY_MAIN
ORDER BY ABANDONED_VALUE_INR DESC NULLS LAST;

-- 7b. Price bands
-- Check the price range before choosing bands.
SELECT 
MIN(PRICE),
MAX(PRICE)
FROM SESSION_PRODUCT;

-- USD 200-1,000 items hold about 59% of abandoned value.
-- Boundaries: exactly 200 falls in "50 - 200", exactly 500 in "200 - 500".
SELECT 
CASE WHEN PRICE < 50 THEN 'UNDER 50'
	WHEN PRICE <= 200 THEN '50 - 200'
	WHEN PRICE <= 500 THEN '200 - 500'
	WHEN PRICE <= 1000 THEN '500 - 1000'
	WHEN PRICE <= 2000 THEN '1000 - 2000'
	ELSE '2000+'
END AS PRICE_BAND,
CASE WHEN PRICE < 50 THEN 1
	WHEN PRICE <= 200 THEN 2
	WHEN PRICE <= 500 THEN 3
	WHEN PRICE <= 1000 THEN 4
	WHEN PRICE <= 2000 THEN 5
	ELSE 6
END AS SORT_ORDER,
COUNT(*) FILTER (WHERE CARTED = 1) AS CARTED_ITEMS,
COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0) AS ABANDONED_ITEMS,
ROUND(((SUM(PRICE) FILTER (WHERE CARTED = 1 AND PURCHASED = 0))*92.86),2) AS ABANDONED_VALUE_INR,
ROUND(100.0*(COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0)) / NULLIF((COUNT(*) FILTER (WHERE CARTED = 1)), 0), 2) AS ABANDONMENT_RATE_PCT
FROM SESSION_PRODUCT
GROUP BY PRICE_BAND, SORT_ORDER
ORDER BY SORT_ORDER;

-- 7c. Hour of day (UTC), based on the first event for the session-product
-- Highest rate at 01:00 (81.88%), lowest at 12:00 (55.26%).
SELECT
EXTRACT(HOUR FROM FIRST_EVENT_TIME) AS HOURS,
COUNT(*) FILTER (WHERE CARTED = 1) AS CARTED_ITEMS,
COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0) AS ABANDONED_ITEMS,
ROUND(((SUM(PRICE) FILTER (WHERE CARTED = 1 AND PURCHASED = 0))*92.86),2) AS ABANDONED_VALUE_INR,
ROUND(100.0*(COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0)) / NULLIF((COUNT(*) FILTER (WHERE CARTED = 1)), 0), 2) AS ABANDONMENT_RATE_PCT
FROM SESSION_PRODUCT
GROUP BY HOURS
ORDER BY HOURS;

-- 7d. Month
-- October 51.46% vs November 65.22%. Cause not verified.
SELECT
EXTRACT(MONTH FROM FIRST_EVENT_TIME) AS MONTHS,
COUNT(*) FILTER (WHERE CARTED = 1) AS CARTED_ITEMS,
COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0) AS ABANDONED_ITEMS,
ROUND(((SUM(PRICE) FILTER (WHERE CARTED = 1 AND PURCHASED = 0))*92.86),2) AS ABANDONED_VALUE_INR,
ROUND(100.0*(COUNT(*) FILTER (WHERE CARTED = 1 AND PURCHASED = 0)) / NULLIF((COUNT(*) FILTER (WHERE CARTED = 1)), 0), 2) AS ABANDONMENT_RATE_PCT
FROM SESSION_PRODUCT
GROUP BY MONTHS	
ORDER BY MONTHS;

-- ======================================================================
-- 8. POWER BI SUMMARY TABLE
-- ======================================================================
SET timezone = 'UTC';

-- Pre-aggregated counts so Power BI does not import raw events.
-- Rates are calculated in DAX (total / total), not stored here.
CREATE TABLE funnel_summary AS (
SELECT 
EXTRACT(MONTH FROM FIRST_EVENT_TIME) AS MONTH,
EXTRACT(HOUR FROM FIRST_EVENT_TIME) AS HOUR,
CATEGORY_MAIN,
CASE WHEN PRICE < 50 THEN 'UNDER 50'
	WHEN PRICE <= 200 THEN '50 - 200'
	WHEN PRICE <= 500 THEN '200 - 500'
	WHEN PRICE <= 1000 THEN '500 - 1000'
	WHEN PRICE <= 2000 THEN '1000 - 2000'
	ELSE '2000+'
END AS PRICE_BAND,
CASE WHEN PRICE < 50 THEN 1
	WHEN PRICE <= 200 THEN 2
	WHEN PRICE <= 500 THEN 3
	WHEN PRICE <= 1000 THEN 4
	WHEN PRICE <= 2000 THEN 5
	ELSE 6
END AS SORT_ORDER,
COUNT(*) FILTER(WHERE VIEWED = 1) AS VIEWED_ITEMS,
COUNT(*) FILTER(WHERE VIEWED = 1 AND CARTED = 1) AS VIEWED_AND_CARTED,
COUNT(*) FILTER(WHERE CARTED = 1) AS CARTED_ITEMS,
COUNT(*) FILTER(WHERE CARTED = 1 AND PURCHASED = 1) AS CARTED_AND_PURCHASED,
COUNT(*) FILTER(WHERE CARTED = 1 AND PURCHASED = 0) AS ABANDONED_ITEMS,
COUNT(*) FILTER(WHERE PURCHASED = 1 AND CARTED = 0) AS PURCHASED_WITHOUT_CART,
ROUND((COALESCE((SUM(PRICE) FILTER (WHERE CARTED = 1 AND PURCHASED = 0)),0)*92.86),2) AS ABANDONED_VALUE_INR
FROM SESSION_PRODUCT
GROUP BY MONTH, HOUR, CATEGORY_MAIN, PRICE_BAND, SORT_ORDER);

-- Reconciliation: 1,660,501 abandoned | 2,678,516 carted | 3,603 rows
SELECT
SUM(ABANDONED_ITEMS),
SUM(CARTED_ITEMS),
COUNT(*)
FROM FUNNEL_SUMMARY;
