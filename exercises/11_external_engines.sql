-- ============================================================
-- EXERCISE 11: EXTERNAL AND UTILITY ENGINES
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ URL engine and table function
--   ✓ MySQL / PostgreSQL engine (syntax reference)
--   ✓ Utility engines: Memory, Null, Buffer, Log, Set, Join
--   ✓ GenerateRandom engine
--   ✓ merge() table function
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 11.1  URL engine and table function
-- ─────────────────────────────────────────────

-- The URL engine/function reads data from an HTTP endpoint on every query.
-- No data is stored locally — it fetches fresh data each time.

-- Table function: ad-hoc query against a URL
-- (uses a CSV hosted in MinIO as a local HTTP endpoint)
SELECT *
FROM url(
    'http://minio:9000/clickhouse-imports/sales_data.csv',
    'CSVWithNames',
    'order_id UInt32,
     customer_id String,
     product_name String,
     category String,
     quantity UInt16,
     unit_price Decimal(10,2),
     order_date DateTime,
     shipping_country String,
     payment_method String,
     is_returned UInt8'
)
LIMIT 5;

-- URL engine: create a persistent table backed by a URL
CREATE TABLE IF NOT EXISTS exam_practice.sales_via_url
(
    order_id          UInt32,
    customer_id       String,
    product_name      String,
    category          String,
    quantity          UInt16,
    unit_price        Decimal(10, 2),
    order_date        DateTime,
    shipping_country  String,
    payment_method    String,
    is_returned       UInt8
)
ENGINE = URL('http://minio:9000/clickhouse-imports/sales_data.csv', 'CSVWithNames');

-- Every SELECT re-fetches from the URL:
SELECT count() FROM exam_practice.sales_via_url;

-- TIP: URL engine tables are read-only by default. INSERT is supported
-- only if the remote server accepts POST/PUT for the given format.
-- The exam tests knowing that URL is stateless — no local storage.


-- ─────────────────────────────────────────────
-- 11.2  MySQL and PostgreSQL engines (syntax reference)
-- ─────────────────────────────────────────────

-- These engines let ClickHouse query external MySQL/PostgreSQL databases
-- directly. Data is read on-the-fly (not stored in ClickHouse).

-- MYSQL ENGINE (syntax only — no MySQL server in this lab):
--
-- CREATE TABLE exam_practice.mysql_users
-- (
--     id UInt32,
--     name String,
--     email String
-- )
-- ENGINE = MySQL('mysql_host:3306', 'remote_db', 'users_table', 'user', 'password');

-- MYSQL TABLE FUNCTION (ad-hoc query):
-- SELECT * FROM mysql('mysql_host:3306', 'remote_db', 'users_table', 'user', 'password');

-- POSTGRESQL ENGINE (syntax only — no PostgreSQL server in this lab):
--
-- CREATE TABLE exam_practice.pg_orders
-- (
--     order_id UInt32,
--     total Decimal(10, 2),
--     created_at DateTime
-- )
-- ENGINE = PostgreSQL('pg_host:5432', 'remote_db', 'orders', 'user', 'password');

-- POSTGRESQL TABLE FUNCTION:
-- SELECT * FROM postgresql('pg_host:5432', 'remote_db', 'orders', 'user', 'password');

-- TIP: Both MySQL and PostgreSQL engines support INSERT as well as SELECT.
-- ClickHouse translates the query to the target database's SQL dialect.
-- WHERE conditions and LIMIT are pushed down to the remote server.

-- HDFS table function (syntax reference):
-- SELECT * FROM hdfs('hdfs://namenode:8020/path/to/file.parquet', 'Parquet');

-- TIP: The exam may ask which table function to use for each storage type:
--   Local files:  file()
--   S3/MinIO:     s3()
--   HTTP URLs:    url()
--   HDFS:         hdfs()
--   MySQL:        mysql()
--   PostgreSQL:   postgresql()
--   ClickHouse:   remote() / remoteSecure()


-- ─────────────────────────────────────────────
-- 11.3  Utility engines
-- ─────────────────────────────────────────────

-- ── Memory engine ──
-- Stores data entirely in RAM. Fast, but data is lost on server restart.
-- Useful for temporary tables, intermediate results, and test fixtures.

CREATE TABLE IF NOT EXISTS exam_practice.temp_results
(
    id UInt32,
    value String
)
ENGINE = Memory;

INSERT INTO exam_practice.temp_results VALUES (1, 'alpha'), (2, 'beta'), (3, 'gamma');
SELECT * FROM exam_practice.temp_results;

-- TIP: Memory tables have no indexes, no compression, and no persistence.
-- Reads are full scans. Use only for small, temporary datasets.


-- ── Null engine ──
-- Accepts writes but discards all data. Reads always return empty.
-- Useful as a target for materialized views (the MV stores data, not the source).

CREATE TABLE IF NOT EXISTS exam_practice.event_sink
(
    event_id UInt32,
    event_type String,
    event_time DateTime
)
ENGINE = Null;

-- Data is discarded:
INSERT INTO exam_practice.event_sink VALUES (1, 'click', now());
SELECT count() FROM exam_practice.event_sink;  -- returns 0

-- TIP: The classic pattern is:
--   1. CREATE TABLE ... ENGINE = Null;           ← receives inserts
--   2. CREATE MATERIALIZED VIEW ... TO target    ← transforms + stores
-- The Null engine avoids double storage (source + MV target).


-- ── Buffer engine ──
-- Buffers writes in memory and flushes to a destination MergeTree table
-- periodically. Useful for absorbing high-frequency inserts.

CREATE TABLE IF NOT EXISTS exam_practice.sales_buffer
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
ENGINE = Buffer(
    'exam_practice',        -- destination database
    'sales_orders',         -- destination table
    16,                     -- num_layers (parallel buffers)
    10, 100,                -- min_time, max_time (seconds before flush)
    10000, 1000000,         -- min_rows, max_rows
    10000000, 100000000     -- min_bytes, max_bytes
);

-- Inserts go to the buffer first, then auto-flush to sales_orders:
INSERT INTO exam_practice.sales_buffer VALUES
    (88881, 'C-9999', 'Buffer Test', 'Electronics', 1, 9.99,
     '2024-03-01 12:00:00', 'United States', 'credit_card', 0);

-- Reads from the buffer include both buffered AND destination data:
SELECT count() FROM exam_practice.sales_buffer;

-- TIP: Buffer engine parameters (min/max for time, rows, bytes):
-- Flush happens when ANY max threshold is reached, or when ALL min
-- thresholds are exceeded. This dual-threshold design balances latency
-- and write efficiency.


-- ── Log engine ──
-- Append-only, no indexes, no marks. Reads are always full scans.
-- Lighter than MergeTree — useful for small auxiliary/log tables.

CREATE TABLE IF NOT EXISTS exam_practice.import_log
(
    imported_at DateTime DEFAULT now(),
    file_name   String,
    row_count   UInt64,
    status      String
)
ENGINE = Log;

INSERT INTO exam_practice.import_log (file_name, row_count, status) VALUES
    ('sales_data.csv', 500, 'success'),
    ('events.tsv', 1000, 'success');

SELECT * FROM exam_practice.import_log;

-- TIP: The Log family includes Log, StripeLog, and TinyLog.
-- Log: one file per column, supports concurrent reads.
-- TinyLog: simplest, no marks file, single-threaded reads.
-- StripeLog: all columns in one file, good for many small tables.


-- ── Set engine ──
-- Stores a set of values. Used exclusively with the IN operator.
-- Data IS persisted to disk (survives restarts).

CREATE TABLE IF NOT EXISTS exam_practice.vip_customers
(
    customer_id LowCardinality(String)
)
ENGINE = Set;

INSERT INTO exam_practice.vip_customers VALUES
    ('C-2001'), ('C-2003'), ('C-2005'), ('C-2010');

-- Use in a query with IN:
SELECT order_id, customer_id, product_name
FROM exam_practice.sales_orders
WHERE customer_id IN exam_practice.vip_customers;

-- TIP: Set engine tables cannot be SELECTed directly — they only work
-- as the right side of an IN clause. This is a common exam gotcha.
-- SELECT * FROM exam_practice.vip_customers;  ← NOT supported


-- ── Join engine ──
-- Pre-loads a hash table in memory for use in JOIN operations.
-- Faster than joining against a MergeTree table for small dimension tables.

CREATE TABLE IF NOT EXISTS exam_practice.country_join
(
    shipping_country String,
    continent        String,
    region           String
)
ENGINE = Join(ANY, LEFT, shipping_country);

INSERT INTO exam_practice.country_join VALUES
    ('United States', 'North America', 'Americas'),
    ('Canada', 'North America', 'Americas'),
    ('Germany', 'Europe', 'EMEA'),
    ('Japan', 'Asia', 'APAC'),
    ('Australia', 'Oceania', 'APAC');

-- Use in a JOIN:
SELECT
    so.order_id,
    so.shipping_country,
    cj.continent,
    cj.region
FROM exam_practice.sales_orders AS so
ANY LEFT JOIN exam_practice.country_join AS cj
    USING (shipping_country)
LIMIT 10;

-- Also usable via joinGet function (like dictGet):
SELECT joinGet('exam_practice.country_join', 'continent', 'Germany');

-- TIP: Join engine vs Dictionary:
-- Both serve dimension lookups. Dictionaries are more flexible
-- (multiple layouts, TTL refresh, external sources). Join engine
-- is simpler when the data is already in ClickHouse.


-- ─────────────────────────────────────────────
-- 11.4  GenerateRandom engine
-- ─────────────────────────────────────────────

-- GenerateRandom produces infinite random rows matching a schema.
-- Useful for benchmarking and testing without external data.

-- As a table function (infinite — always use LIMIT):
SELECT *
FROM generateRandom(
    'user_id UInt32, name String, score Float64, ts DateTime',
    42,      -- random seed (for reproducibility)
    10,      -- max string length
    5        -- max array length (for Array types)
)
LIMIT 10;

-- As a table engine:
CREATE TABLE IF NOT EXISTS exam_practice.random_users
(
    user_id   UInt32,
    username  String,
    score     Float32,
    signup    Date
)
ENGINE = GenerateRandom(42, 8, 3);

-- Every SELECT generates fresh random data:
SELECT * FROM exam_practice.random_users LIMIT 5;
SELECT * FROM exam_practice.random_users LIMIT 5;  -- different rows!

-- TIP: GenerateRandom tables cannot be inserted into — they are read-only
-- and always produce new random data. To persist random data, use
-- INSERT INTO real_table SELECT * FROM generateRandom(...) LIMIT N;


-- ─────────────────────────────────────────────
-- 11.5  merge() table function
-- ─────────────────────────────────────────────

-- merge() queries multiple tables matching a regex pattern as if
-- they were a single table. No Distributed engine needed.

-- Query all tables in exam_practice whose name starts with 'sales':
SELECT count(), _table
FROM merge('exam_practice', '^sales')
GROUP BY _table
ORDER BY _table;

-- TIP: _table is a virtual column that indicates which table each row
-- came from. Other virtual columns: _part, _partition_id, _part_offset.

-- merge() is useful for:
-- • Querying across partitioned tables (sales_2023, sales_2024, ...)
-- • Combining data from MV target tables
-- • Quick cross-table analysis without UNION ALL

-- You can also create a persistent Merge engine table:
CREATE TABLE IF NOT EXISTS exam_practice.all_sales_merge
AS exam_practice.sales_orders
ENGINE = Merge('exam_practice', '^sales');

SELECT count(), _table
FROM exam_practice.all_sales_merge
GROUP BY _table;

-- TIP: Merge engine (capital M) is different from MergeTree.
-- Merge = virtual fan-out over multiple tables (no data stored).
-- MergeTree = columnar storage engine with indexes and merges.


-- ─────────────────────────────────────────────
-- 11.6  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 11.A:
-- Create a Null engine table called exam_practice.clickstream_null
-- with columns: ts DateTime, user_id UInt32, action String.
-- Create a materialized view that counts actions per minute into
-- a SummingMergeTree target table. Insert 5 rows and verify
-- the MV target has the aggregated counts.

-- CHALLENGE 11.B:
-- Create a Set engine table with 5 product names. Write a query
-- that filters sales_orders to only show orders for those products.

-- CHALLENGE 11.C:
-- Use generateRandom() to create 1 million rows with schema:
-- (id UInt64, category LowCardinality(String), amount Decimal(10,2), created_at DateTime)
-- Insert them into a MergeTree table. Then query system.parts to see
-- how many parts were created and their sizes.

-- CHALLENGE 11.D:
-- Write the correct MySQL engine CREATE TABLE syntax (don't run it)
-- for a table that reads from mysql_host:3306, database 'shop',
-- table 'products', with columns: id UInt32, name String, price Float64.
-- Then write the equivalent using the mysql() table function.
