-- ============================================================
-- EXERCISE 4: OPTIMIZING QUERY PERFORMANCE
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ Materialized views (non-aggregated)
--   ✓ Materialized views with AggregatingMergeTree / SummingMergeTree
--   ✓ Projections
--   ✓ Skipping indexes (set, minmax, bloom_filter)
--   ✓ PREWHERE vs WHERE
--   ✓ EXPLAIN / EXPLAIN INDEXES / EXPLAIN PIPELINE
--   ✓ system.query_log profiling
--   ✓ Partition management (PARTITION BY, DROP/DETACH/ATTACH/MOVE)
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 4.1  Materialized View – Non-aggregation
-- ─────────────────────────────────────────────

-- Scenario: We frequently query only US orders. Let's create a
-- materialized view that automatically filters and stores US orders.

CREATE TABLE IF NOT EXISTS exam_practice.us_orders_mv_target
(
    order_id          UInt32,
    customer_id       LowCardinality(String),
    product_name      String,
    category          LowCardinality(String),
    quantity          UInt16,
    unit_price        Decimal(10, 2),
    order_date        DateTime,
    payment_method    LowCardinality(String),
    is_returned       UInt8
)
ENGINE = MergeTree()
ORDER BY (order_date, category, order_id);

CREATE MATERIALIZED VIEW IF NOT EXISTS exam_practice.us_orders_mv
TO exam_practice.us_orders_mv_target
AS
SELECT
    order_id,
    customer_id,
    product_name,
    category,
    quantity,
    unit_price,
    order_date,
    payment_method,
    is_returned
FROM exam_practice.sales_orders
WHERE shipping_country = 'United States';

-- Backfill existing data into the MV target table
INSERT INTO exam_practice.us_orders_mv_target
SELECT
    order_id,
    customer_id,
    product_name,
    category,
    quantity,
    unit_price,
    order_date,
    payment_method,
    is_returned
FROM exam_practice.sales_orders
WHERE shipping_country = 'United States';

-- Verify
SELECT count() FROM exam_practice.us_orders_mv_target;

-- Any new inserts to sales_orders with shipping_country='United States'
-- will automatically appear in us_orders_mv_target.

-- Test: Insert a new US order
INSERT INTO exam_practice.sales_orders VALUES
    (9999, 'C-9999', 'Test Product', 'Electronics', 1, 19.99,
     '2024-03-01 12:00:00', 'United States', 'credit_card', 0);

-- Check it appeared in the MV
SELECT * FROM exam_practice.us_orders_mv_target
WHERE order_id = 9999;


-- ─────────────────────────────────────────────
-- 4.2  Materialized View – AggregatingMergeTree
-- ─────────────────────────────────────────────

-- Scenario: Pre-aggregate daily revenue, order count, and unique
-- customers per category for fast dashboard queries.

CREATE TABLE IF NOT EXISTS exam_practice.daily_category_stats_target
(
    order_day      Date,
    category       LowCardinality(String),
    order_count    AggregateFunction(count, UInt32),
    total_revenue  AggregateFunction(sum, Decimal(12, 2)),
    unique_customers AggregateFunction(uniq, String)
)
ENGINE = AggregatingMergeTree()
ORDER BY (order_day, category);

CREATE MATERIALIZED VIEW IF NOT EXISTS exam_practice.daily_category_stats_mv
TO exam_practice.daily_category_stats_target
AS
SELECT
    toDate(order_date) AS order_day,
    category,
    countState() AS order_count,
    sumState(toDecimal64(quantity * unit_price, 2)) AS total_revenue,
    uniqState(customer_id) AS unique_customers
FROM exam_practice.sales_orders
GROUP BY order_day, category;

-- Backfill
INSERT INTO exam_practice.daily_category_stats_target
SELECT
    toDate(order_date) AS order_day,
    category,
    countState() AS order_count,
    sumState(toDecimal64(quantity * unit_price, 2)) AS total_revenue,
    uniqState(customer_id) AS unique_customers
FROM exam_practice.sales_orders
GROUP BY order_day, category;

-- Query the aggregated MV (use *Merge combinators to finalize)
SELECT
    order_day,
    category,
    countMerge(order_count) AS orders,
    sumMerge(total_revenue) AS revenue,
    uniqMerge(unique_customers) AS customers
FROM exam_practice.daily_category_stats_target
GROUP BY order_day, category
ORDER BY order_day, category;


-- ─────────────────────────────────────────────
-- 4.3  Materialized View – SummingMergeTree
-- ─────────────────────────────────────────────

-- Scenario: Keep running totals of revenue and quantity per country.

CREATE TABLE IF NOT EXISTS exam_practice.country_totals_target
(
    shipping_country  LowCardinality(String),
    total_quantity    UInt64,
    total_revenue     Decimal(14, 2),
    order_count       UInt64
)
ENGINE = SummingMergeTree()
ORDER BY shipping_country;

CREATE MATERIALIZED VIEW IF NOT EXISTS exam_practice.country_totals_mv
TO exam_practice.country_totals_target
AS
SELECT
    shipping_country,
    toUInt64(quantity) AS total_quantity,
    toDecimal64(quantity * unit_price, 2) AS total_revenue,
    toUInt64(1) AS order_count
FROM exam_practice.sales_orders;

-- Backfill
INSERT INTO exam_practice.country_totals_target
SELECT
    shipping_country,
    toUInt64(sum(quantity)),
    sum(toDecimal64(quantity * unit_price, 2)),
    toUInt64(count())
FROM exam_practice.sales_orders
GROUP BY shipping_country;

-- Query (use GROUP BY + sum for correctness before parts merge)
SELECT
    shipping_country,
    sum(total_quantity) AS qty,
    sum(total_revenue) AS revenue,
    sum(order_count) AS orders
FROM exam_practice.country_totals_target
GROUP BY shipping_country
ORDER BY revenue DESC;


-- ─────────────────────────────────────────────
-- 4.4  Projections
-- ─────────────────────────────────────────────

-- Projections are alternative orderings of data stored alongside
-- the main table. ClickHouse picks the best projection automatically.

-- Add a projection to sales_orders for queries by customer_id
ALTER TABLE exam_practice.sales_orders
    ADD PROJECTION IF NOT EXISTS proj_by_customer (
        SELECT *
        ORDER BY (customer_id, order_date)
    );

-- Materialise the projection for existing data
ALTER TABLE exam_practice.sales_orders
    MATERIALIZE PROJECTION proj_by_customer;

-- Now queries filtering by customer_id will use this projection
-- automatically. Let's test:
SELECT *
FROM exam_practice.sales_orders
WHERE customer_id = 'C-2001'
ORDER BY order_date;

-- Add an aggregating projection for category-level stats
ALTER TABLE exam_practice.sales_orders
    ADD PROJECTION IF NOT EXISTS proj_category_stats (
        SELECT
            category,
            count() AS cnt,
            sum(toDecimal64(quantity * unit_price, 2)) AS revenue
        GROUP BY category
    );

ALTER TABLE exam_practice.sales_orders
    MATERIALIZE PROJECTION proj_category_stats;

-- This query may use the projection automatically:
SELECT category, count() AS cnt,
       sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
GROUP BY category;


-- ─────────────────────────────────────────────
-- 4.5  Skipping Indexes
-- ─────────────────────────────────────────────

-- SET INDEX: stores a set of unique values in each granule.
-- Useful for columns used with IN or = operators.

ALTER TABLE exam_practice.sales_orders
    ADD INDEX IF NOT EXISTS idx_payment_method payment_method
    TYPE set(100) GRANULARITY 4;

ALTER TABLE exam_practice.sales_orders
    MATERIALIZE INDEX idx_payment_method;

-- Now filtering by payment_method can skip granules:
SELECT count() FROM exam_practice.sales_orders
WHERE payment_method = 'paypal';


-- MINMAX INDEX: stores min and max values per granule.
-- Useful for range queries on non-primary-key columns.

ALTER TABLE exam_practice.sales_orders
    ADD INDEX IF NOT EXISTS idx_unit_price unit_price
    TYPE minmax GRANULARITY 4;

ALTER TABLE exam_practice.sales_orders
    MATERIALIZE INDEX idx_unit_price;

-- Now range queries on unit_price can skip granules:
SELECT count() FROM exam_practice.sales_orders
WHERE unit_price BETWEEN 50 AND 100;


-- Bloom filter index on product_name for substring searches
ALTER TABLE exam_practice.web_events
    ADD INDEX IF NOT EXISTS idx_page_url page_url
    TYPE bloom_filter(0.01) GRANULARITY 4;

ALTER TABLE exam_practice.web_events
    MATERIALIZE INDEX idx_page_url;


-- ─────────────────────────────────────────────
-- 4.6  Verify indexes are being used
-- ─────────────────────────────────────────────

-- Check which indexes exist on a table
SELECT name, type_full, expr, granularity
FROM system.data_skipping_indices
WHERE table = 'sales_orders' AND database = 'exam_practice';

-- Check projections
SELECT name, type
FROM system.projections
WHERE table = 'sales_orders' AND database = 'exam_practice';


-- ─────────────────────────────────────────────
-- 4.7  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 4.A:
-- Create a materialized view that pre-computes hourly event counts
-- and unique users per event_type from web_events, using AggregatingMergeTree.

-- CHALLENGE 4.B:
-- Add a projection to web_events that orders data by
-- (user_id, event_timestamp) for efficient user-timeline queries.

-- CHALLENGE 4.C:
-- Add a minmax skipping index on duration_ms in the web_events table,
-- then write a query that would benefit from it.


-- ─────────────────────────────────────────────
-- 4.8  PREWHERE vs WHERE
-- ─────────────────────────────────────────────

-- PREWHERE is ClickHouse's most distinctive optimization. It reads only
-- the filtered column(s) first, skips non-matching granules, then reads
-- the remaining columns only for the rows that passed the filter.
-- WHERE reads ALL columns first, then filters.

-- PREWHERE example: ClickHouse reads 'category' alone to skip granules,
-- then decompresses other columns only for matching rows.
SELECT order_id, product_name, unit_price
FROM exam_practice.sales_orders
PREWHERE category = 'Electronics'
WHERE unit_price > 50;

-- TIP: ClickHouse auto-promotes WHERE conditions to PREWHERE when safe
-- (optimize_move_to_prewhere = 1 by default). You need explicit PREWHERE
-- only when you want to guarantee evaluation order or the optimizer misses it.

-- Verify the setting is on:
SELECT value FROM system.settings WHERE name = 'optimize_move_to_prewhere';

-- For web_events: filter on event_type before decompressing all other columns
SELECT user_id, page_url, duration_ms
FROM exam_practice.web_events
PREWHERE event_type = 'purchase'
WHERE duration_ms > 1000;

-- When NOT to use PREWHERE:
-- • Array / Nested columns cannot be used in PREWHERE
-- • If the PREWHERE column is highly unique (low selectivity benefit)
-- • If the column IS also read in SELECT (it still gets re-read after filtering)


-- ─────────────────────────────────────────────
-- 4.9  EXPLAIN and query analysis
-- ─────────────────────────────────────────────

-- EXPLAIN: logical plan (AST-level overview)
EXPLAIN
SELECT category, sum(toDecimal64(quantity * unit_price, 2)) AS revenue
FROM exam_practice.sales_orders
WHERE category = 'Electronics'
GROUP BY category;

-- EXPLAIN INDEXES = 1: shows which parts, skipping indexes, and projections
-- are selected for the query. This is the most exam-relevant form.
EXPLAIN INDEXES = 1
SELECT count()
FROM exam_practice.sales_orders
WHERE payment_method = 'paypal';
-- You should see idx_payment_method listed as a used skipping index
-- (created in section 4.5 above).

-- EXPLAIN PIPELINE: physical execution plan (processors, threads, merges)
EXPLAIN PIPELINE
SELECT category, count()
FROM exam_practice.sales_orders
GROUP BY category;

-- EXPLAIN PIPELINE graph = 1 produces DOT format for visual rendering
EXPLAIN PIPELINE graph = 1
SELECT category, count()
FROM exam_practice.sales_orders
GROUP BY category;

-- Compare index usage for a query with and without the skipping index
-- (first drop and re-add to demonstrate both states):
EXPLAIN INDEXES = 1
SELECT order_id, product_name
FROM exam_practice.sales_orders
WHERE payment_method = 'credit_card';

EXPLAIN INDEXES = 1
SELECT order_id, product_name
FROM exam_practice.web_events
WHERE page_url LIKE '%checkout%';
-- Should show idx_page_url bloom_filter index is used.


-- ─────────────────────────────────────────────
-- 4.10  system.query_log profiling
-- ─────────────────────────────────────────────

-- Run a query first, then flush logs (default flush interval is 7.5s):
SELECT count(), sum(toDecimal64(quantity * unit_price, 2))
FROM exam_practice.sales_orders
WHERE shipping_country = 'United States';

SYSTEM FLUSH LOGS;

-- Find the most recent queries with performance metrics
SELECT
    query_id,
    left(query, 80)             AS query_preview,
    query_duration_ms,
    read_rows,
    read_bytes,
    result_rows,
    formatReadableSize(memory_usage) AS memory,
    toDateTime(event_time)      AS ran_at
FROM system.query_log
WHERE type = 'QueryFinish'
  AND query NOT LIKE '%system.query_log%'
  AND database = 'exam_practice'
ORDER BY event_time DESC
LIMIT 5;

-- TIP: read_rows >> result_rows signals poor index usage — ClickHouse read
-- many rows but returned few. Investigate primary key or add a skipping index.

-- Compare PREWHERE vs WHERE on the same filter by checking read_bytes:
SELECT query, read_rows, read_bytes
FROM system.query_log
WHERE type = 'QueryFinish'
  AND query LIKE '%payment_method%'
ORDER BY event_time DESC
LIMIT 4;


-- ─────────────────────────────────────────────
-- 4.11  Partition Management
-- ─────────────────────────────────────────────

-- Create a version of sales_orders with explicit monthly partitioning
CREATE TABLE IF NOT EXISTS exam_practice.sales_partitioned
(
    order_id          UInt32,
    customer_id       LowCardinality(String),
    product_name      String,
    category          LowCardinality(String),
    quantity          UInt16,
    unit_price        Decimal(10, 2),
    order_date        DateTime,
    shipping_country  LowCardinality(String),
    payment_method    LowCardinality(String),
    is_returned       UInt8
)
ENGINE = MergeTree()
PARTITION BY toYYYYMM(order_date)    -- monthly partitions
ORDER BY (order_date, category, order_id);

INSERT INTO exam_practice.sales_partitioned
SELECT * FROM exam_practice.sales_orders;

-- TIP: toYYYYMM() returns a UInt32 — the idiomatic partition key for time-series.
-- Prefer coarse-grained partitions (monthly/yearly) over fine-grained (daily).
-- Too many small partitions → too many files → degraded performance.

-- Inspect current partitions
SELECT
    partition,
    partition_id,
    count()                                 AS part_count,
    sum(rows)                               AS row_count,
    formatReadableSize(sum(bytes_on_disk))  AS size_on_disk
FROM system.parts
WHERE database = 'exam_practice'
  AND table = 'sales_partitioned'
  AND active = 1
GROUP BY partition, partition_id
ORDER BY partition;

-- DROP a specific partition (permanently removes all data in that month)
ALTER TABLE exam_practice.sales_partitioned DROP PARTITION '202401';

-- Verify January data is gone
SELECT count() FROM exam_practice.sales_partitioned
WHERE toYYYYMM(order_date) = 202401;    -- returns 0

-- DETACH: moves partition out of the active set but keeps data on disk
ALTER TABLE exam_practice.sales_partitioned DETACH PARTITION '202402';

-- ATTACH: makes a detached partition active again
ALTER TABLE exam_practice.sales_partitioned ATTACH PARTITION '202402';

-- MOVE PARTITION to another table (archive pattern)
CREATE TABLE IF NOT EXISTS exam_practice.sales_archive
AS exam_practice.sales_partitioned;

ALTER TABLE exam_practice.sales_partitioned
    MOVE PARTITION '202402' TO TABLE exam_practice.sales_archive;

-- Partition pruning: ClickHouse skips entire partitions when the WHERE clause
-- is on the PARTITION BY column (or a derivation of it).
-- EXPLAIN INDEXES = 1 confirms only the relevant partition is scanned.
EXPLAIN INDEXES = 1
SELECT count()
FROM exam_practice.sales_partitioned
WHERE order_date >= '2024-03-01' AND order_date < '2024-04-01';
-- The output should show only the 202403 partition is read.


-- CHALLENGE 4.D:
-- Run EXPLAIN INDEXES = 1 on a query filtering by payment_method = 'credit_card'
-- against sales_orders. Identify which skipping index is listed.
-- Then drop that index, run the query again, and compare read_bytes in
-- system.query_log between the two runs.

-- CHALLENGE 4.E:
-- Create a version of web_events with PARTITION BY toYYYYMM(event_timestamp).
-- Drop the January 2024 partition. Verify the row count before and after.
-- Write an EXPLAIN INDEXES = 1 query demonstrating partition pruning.
