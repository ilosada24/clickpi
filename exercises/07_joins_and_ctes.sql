-- ============================================================
-- EXERCISE 7: JOINS, CTEs, AND SUBQUERIES
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ INNER, LEFT, RIGHT, FULL OUTER JOIN
--   ✓ ANY vs ALL JOIN semantics (ClickHouse-specific)
--   ✓ CROSS JOIN and self-join
--   ✓ JOIN performance tips (dictionary, IN, join_algorithm)
--   ✓ CTEs (WITH clause) — single and multi-step pipelines
--   ✓ Subqueries (scalar, FROM, IN)
--   ✓ UNION ALL / UNION DISTINCT
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first (creates exam_practice tables).

-- ─────────────────────────────────────────────
-- Setup: customer ↔ user bridge table
-- ─────────────────────────────────────────────

-- sales_orders uses customer_id (C-2001..C-2027).
-- web_events   uses user_id    (U-1001..U-1010).
-- This map links the two for JOIN examples.
-- C-2011..C-2027 intentionally have NO matching web_events (LEFT JOIN demos).

CREATE TABLE IF NOT EXISTS exam_practice.customer_user_map
(
    customer_id  LowCardinality(String),
    user_id      String
)
ENGINE = MergeTree()
ORDER BY customer_id;

INSERT INTO exam_practice.customer_user_map VALUES
    ('C-2001', 'U-1001'),
    ('C-2002', 'U-1002'),
    ('C-2003', 'U-1003'),
    ('C-2004', 'U-1004'),
    ('C-2005', 'U-1005'),
    ('C-2006', 'U-1006'),
    ('C-2007', 'U-1007'),
    ('C-2008', 'U-1008'),
    ('C-2009', 'U-1009'),
    ('C-2010', 'U-1010');


-- ─────────────────────────────────────────────
-- 7.1  INNER JOIN
-- ─────────────────────────────────────────────

-- Find orders where the customer also had a 'purchase' web event on the same day.
-- Three-table join: sales_orders → customer_user_map → web_events
SELECT
    so.order_id,
    so.customer_id,
    so.product_name,
    we.session_id,
    we.device_type
FROM exam_practice.sales_orders AS so
INNER JOIN exam_practice.customer_user_map AS m
    ON so.customer_id = m.customer_id
INNER JOIN exam_practice.web_events AS we
    ON  m.user_id          = we.user_id
    AND toDate(so.order_date) = toDate(we.event_timestamp)
    AND we.event_type      = 'purchase'
ORDER BY so.order_id;

-- USING shorthand: when both tables have a column with the same name
-- (useful after the first join produces user_id in both sides):
SELECT so.order_id, so.product_name, we.session_id
FROM exam_practice.sales_orders AS so
INNER JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
INNER JOIN exam_practice.web_events AS we USING (user_id)
WHERE we.event_type = 'purchase'
LIMIT 10;

-- TIP: INNER JOIN only returns rows that match on BOTH sides.
-- Every unmatched row from either table is silently dropped.


-- ─────────────────────────────────────────────
-- 7.2  LEFT JOIN and NULL handling
-- ─────────────────────────────────────────────

-- Show all orders, with web event info if it exists (NULL otherwise).
-- Because join_use_nulls = 0 by default in ClickHouse, unmatched columns
-- contain the type's DEFAULT value ('' for String, 0 for numeric), NOT NULL.
SELECT
    so.order_id,
    so.customer_id,
    so.product_name,
    we.session_id,
    we.event_type
FROM exam_practice.sales_orders AS so
LEFT JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
LEFT JOIN exam_practice.web_events AS we
    ON m.user_id = we.user_id AND we.event_type = 'purchase'
ORDER BY so.order_id
LIMIT 15;

-- Find customers with NO matching purchase event (anti-join pattern).
-- Because unmatched strings default to '' (not NULL), we check for empty string:
SELECT so.customer_id, so.product_name, so.shipping_country
FROM exam_practice.sales_orders AS so
LEFT JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
LEFT JOIN exam_practice.web_events AS we
    ON m.user_id = we.user_id AND we.event_type = 'purchase'
WHERE we.user_id = ''    -- '' is the String default when there is no match
LIMIT 10;

-- TIP: Enable join_use_nulls = 1 for SQL-standard NULL behavior on unmatched rows.
-- Default (0) is faster but breaks the IS NULL anti-join pattern.
SET join_use_nulls = 1;

SELECT so.customer_id, we.session_id
FROM exam_practice.sales_orders AS so
LEFT JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
LEFT JOIN exam_practice.web_events AS we ON m.user_id = we.user_id
WHERE we.user_id IS NULL   -- now works as expected
LIMIT 5;

SET join_use_nulls = 0;   -- restore default


-- ─────────────────────────────────────────────
-- 7.3  ANY vs ALL semantics (ClickHouse-specific)
-- ─────────────────────────────────────────────

-- ClickHouse JOIN defaults: ALL INNER JOIN and ANY LEFT JOIN.
-- • ANY: return the FIRST matching right-side row per left row (deduplicates right)
-- • ALL: return ALL matching right-side rows (standard SQL behaviour)

-- ANY LEFT JOIN: each order gets at most ONE web event row (the first one found)
SELECT
    so.order_id,
    so.customer_id,
    we.event_type,
    we.session_id
FROM exam_practice.sales_orders AS so
ANY LEFT JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
ANY LEFT JOIN exam_practice.web_events AS we ON m.user_id = we.user_id
ORDER BY so.order_id
LIMIT 10;

-- ALL LEFT JOIN: each order is repeated for every matching web event
SELECT
    so.order_id,
    so.customer_id,
    we.event_type,
    we.session_id
FROM exam_practice.sales_orders AS so
ALL LEFT JOIN exam_practice.customer_user_map AS m ON so.customer_id = m.customer_id
ALL LEFT JOIN exam_practice.web_events AS we ON m.user_id = we.user_id
ORDER BY so.order_id
LIMIT 15;

-- NOTE: The gotcha. With join_use_nulls = 0 (default):
SELECT value FROM (SELECT 1 AS x) AS a
LEFT JOIN (SELECT 2 AS x, 'found' AS value) AS b USING (x);
-- Returns '' (empty string), NOT NULL, because the join produces no match
-- and String defaults to ''. Only returns 'found' if join_use_nulls = 1.


-- ─────────────────────────────────────────────
-- 7.4  RIGHT JOIN and FULL OUTER JOIN
-- ─────────────────────────────────────────────

-- RIGHT JOIN: all rows from the RIGHT table, matched rows from the left.
-- Use country_info to show every country with its order count (0 if none).
SELECT
    ci.country_name,
    ci.continent,
    count(so.order_id) AS order_count
FROM exam_practice.sales_orders AS so
RIGHT JOIN exam_practice.country_info AS ci
    ON so.shipping_country = ci.country_name
GROUP BY ci.country_name, ci.continent
ORDER BY order_count DESC;

-- FULL OUTER JOIN: all rows from both sides.
-- Rows with no match show the other side's columns as defaults (or NULL if join_use_nulls=1).
SELECT
    so.shipping_country AS sales_country,
    ci.country_name,
    ci.continent
FROM exam_practice.sales_orders AS so
FULL JOIN exam_practice.country_info AS ci
    ON so.shipping_country = ci.country_name
WHERE so.shipping_country = '' OR ci.country_name = ''
LIMIT 10;


-- ─────────────────────────────────────────────
-- 7.5  CROSS JOIN
-- ─────────────────────────────────────────────

-- CROSS JOIN produces every combination of rows from both tables.
-- Useful for generating pair-wise comparisons or heat-map data.

-- Every distinct category pair (upper-triangle only to avoid duplicates):
SELECT a.category AS cat_a, b.category AS cat_b, 'pair' AS combo
FROM (SELECT DISTINCT category FROM exam_practice.sales_orders) AS a
CROSS JOIN (SELECT DISTINCT category FROM exam_practice.sales_orders) AS b
WHERE a.category < b.category
ORDER BY cat_a, cat_b;

-- TIP: CROSS JOIN with large tables is expensive — O(n²) rows.
-- Always add a WHERE clause to limit output.


-- ─────────────────────────────────────────────
-- 7.6  JOIN performance tips
-- ─────────────────────────────────────────────

-- 1. Put the LARGER table on the LEFT — ClickHouse streams the left table
--    and loads the right table into a hash table in memory.

-- 2. Dictionary lookup is faster than JOIN for small dimension tables:
SELECT
    order_id,
    shipping_country,
    dictGet('exam_practice.country_dict', 'continent', shipping_country) AS continent
FROM exam_practice.sales_orders
LIMIT 10;
-- No JOIN needed. dictGet is O(1) per row with a hash-layout dictionary.

-- 3. IN instead of JOIN for simple set-membership tests:
SELECT order_id, customer_id
FROM exam_practice.sales_orders
WHERE customer_id IN (
    SELECT customer_id FROM exam_practice.customer_user_map
);
-- Equivalent to INNER JOIN but avoids duplicating left rows when the right
-- side has multiple matches.

-- 4. join_algorithm setting:
--    'hash'          — default, loads the right table into memory
--    'partial_merge' — spills to disk, handles large right tables
--    'auto'          — ClickHouse chooses based on available memory

-- Show current join algorithm:
SELECT value FROM system.settings WHERE name = 'join_algorithm';


-- ─────────────────────────────────────────────
-- 7.7  CTEs (WITH clause)
-- ─────────────────────────────────────────────

-- ── Single CTE ──

-- Compute per-category revenue, then filter to categories above a threshold
WITH category_stats AS (
    SELECT
        category,
        count()                                          AS order_count,
        sum(toDecimal64(quantity * unit_price, 2))       AS revenue,
        avg(unit_price)                                  AS avg_price
    FROM exam_practice.sales_orders
    GROUP BY category
)
SELECT *
FROM category_stats
WHERE revenue > 200
ORDER BY revenue DESC;


-- ── Multi-step CTE pipeline ──

-- Step 1: identify top 5 customers by spend
-- Step 2: map them to their user_id
-- Step 3: count how many web events each one generated
WITH
top_customers AS (
    SELECT
        customer_id,
        sum(toDecimal64(quantity * unit_price, 2)) AS total_spent
    FROM exam_practice.sales_orders
    GROUP BY customer_id
    ORDER BY total_spent DESC
    LIMIT 5
),
mapped_users AS (
    SELECT tc.customer_id, tc.total_spent, m.user_id
    FROM top_customers AS tc
    LEFT JOIN exam_practice.customer_user_map AS m ON tc.customer_id = m.customer_id
)
SELECT
    mu.customer_id,
    mu.total_spent,
    count(we.event_id) AS web_events
FROM mapped_users AS mu
LEFT JOIN exam_practice.web_events AS we ON mu.user_id = we.user_id
GROUP BY mu.customer_id, mu.total_spent
ORDER BY mu.total_spent DESC;

-- TIP: CTEs in ClickHouse are inlined (not materialised) — they are re-evaluated
-- each time they are referenced. For expensive sub-queries referenced multiple
-- times, consider a temporary table or subquery materialisation instead.


-- ─────────────────────────────────────────────
-- 7.8  Subqueries
-- ─────────────────────────────────────────────

-- ── Scalar subquery ──

-- Orders above the overall average price
SELECT order_id, product_name, unit_price
FROM exam_practice.sales_orders
WHERE unit_price > (SELECT avg(unit_price) FROM exam_practice.sales_orders)
ORDER BY unit_price DESC;


-- ── Subquery in FROM ──

SELECT category, avg_revenue
FROM (
    SELECT
        category,
        avg(toDecimal64(quantity * unit_price, 2)) AS avg_revenue
    FROM exam_practice.sales_orders
    GROUP BY category
) AS cat_avgs
WHERE avg_revenue > 50
ORDER BY avg_revenue DESC;


-- ── IN with subquery ──

-- Orders from customers who appear in the web_events table
SELECT order_id, customer_id, product_name
FROM exam_practice.sales_orders
WHERE customer_id IN (
    SELECT customer_id
    FROM exam_practice.customer_user_map
    WHERE user_id IN (
        SELECT DISTINCT user_id FROM exam_practice.web_events
    )
)
ORDER BY order_id;


-- ─────────────────────────────────────────────
-- 7.9  UNION ALL / UNION DISTINCT
-- ─────────────────────────────────────────────

-- UNION ALL: combine result sets, keeps duplicates (more efficient)
SELECT order_id, product_name, category, unit_price
FROM exam_practice.sales_orders WHERE category = 'Electronics'
UNION ALL
SELECT order_id, product_name, category, unit_price
FROM exam_practice.sales_orders WHERE category = 'Furniture'
ORDER BY unit_price DESC;

-- UNION DISTINCT: deduplicates the combined result (more expensive)
SELECT shipping_country FROM exam_practice.sales_orders WHERE category = 'Electronics'
UNION DISTINCT
SELECT shipping_country FROM exam_practice.sales_orders WHERE category = 'Furniture'
ORDER BY shipping_country;

-- TIP: ClickHouse also supports INTERSECT and EXCEPT for set operations.
SELECT category FROM exam_practice.sales_orders WHERE payment_method = 'credit_card'
INTERSECT
SELECT category FROM exam_practice.sales_orders WHERE shipping_country = 'Germany';


-- ─────────────────────────────────────────────
-- 7.10  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 7.A:
-- Using only JOINs (no subqueries), find the average duration_ms from
-- web_events for customers whose total order spend exceeds $100.
-- Hint: join sales_orders → customer_user_map → web_events, aggregate.

-- CHALLENGE 7.B:
-- Write a CTE that ranks categories by total revenue (DESC), then returns
-- only rank 1 and rank 2. Use ROW_NUMBER() in the CTE.

-- CHALLENGE 7.C:
-- Find all country_info countries that appear in sales_orders.shipping_country
-- using an INNER JOIN. Then rewrite the same query using IN. Confirm they
-- return the same set of country names.

-- CHALLENGE 7.D:
-- Explain in a comment the difference between ANY LEFT JOIN and ALL LEFT JOIN.
-- Then write both versions joining sales_orders → web_events via
-- customer_user_map. Count the result rows of each and explain the difference.
