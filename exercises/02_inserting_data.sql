-- ============================================================
-- EXERCISE 2: INSERTING DATA
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ Insert a local file into a table
--   ✓ Insert a file from cloud storage (MinIO/S3)
--   ✓ Insert Parquet, CSV, TSV files
--   ✓ Minor transformations during insert
--   ✓ Insert data from one table into another
-- ============================================================

-- PREREQUISITE: Run exercise 01 first to create the database and tables.

-- ─────────────────────────────────────────────
-- 2.1  Insert a local CSV file
-- ─────────────────────────────────────────────

-- Sample data files are mounted in the ClickHouse user_files directory.
INSERT INTO exam_practice.sales_orders
SELECT *
FROM file('sales_data.csv', 'CSVWithNames',
    'order_id UInt32,
     customer_id String,
     product_name String,
     category String,
     quantity UInt16,
     unit_price Decimal(10,2),
     order_date DateTime,
     shipping_country String,
     payment_method String,
     is_returned UInt8');

-- Verify the data was loaded
SELECT count() AS total_orders FROM exam_practice.sales_orders;
SELECT * FROM exam_practice.sales_orders LIMIT 5;


-- ─────────────────────────────────────────────
-- 2.2  Insert a local TSV file
-- ─────────────────────────────────────────────

INSERT INTO exam_practice.web_events
SELECT *
FROM file('events.tsv', 'TabSeparatedWithNames',
    'event_id UInt32,
     user_id String,
     event_type String,
     page_url String,
     referrer Nullable(String),
     device_type String,
     browser String,
     country String,
     event_timestamp DateTime,
     session_id String,
     duration_ms UInt32');

-- Verify
SELECT count() AS total_events FROM exam_practice.web_events;


-- ─────────────────────────────────────────────
-- 2.3  Insert from cloud storage (MinIO / S3)
-- ─────────────────────────────────────────────

-- The minio-setup container uploads files to the 'clickhouse-imports' bucket.
-- Use the s3() table function to read from MinIO:

-- Read the CSV from MinIO (just select, no insert yet)
SELECT *
FROM s3(
    'http://minio:9000/clickhouse-imports/sales_data.csv',
    'minioadmin',
    'minioadmin123',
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

-- Insert from MinIO into a new table
CREATE TABLE IF NOT EXISTS exam_practice.sales_from_s3 AS exam_practice.sales_orders;

INSERT INTO exam_practice.sales_from_s3
SELECT *
FROM s3(
    'http://minio:9000/clickhouse-imports/sales_data.csv',
    'minioadmin',
    'minioadmin123',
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
);

-- Read the TSV from MinIO
SELECT count()
FROM s3(
    'http://minio:9000/clickhouse-imports/events.tsv',
    'minioadmin',
    'minioadmin123',
    'TabSeparatedWithNames'
);


-- ─────────────────────────────────────────────
-- 2.4  Export as Parquet, then re-import
-- ─────────────────────────────────────────────

-- Export current data to a local Parquet file
INSERT INTO FUNCTION file('sales_export.parquet', 'Parquet')
SELECT * FROM exam_practice.sales_orders;

-- Read the Parquet file back
SELECT count() FROM file('sales_export.parquet', 'Parquet');

-- Insert Parquet into a new table
CREATE TABLE IF NOT EXISTS exam_practice.sales_from_parquet AS exam_practice.sales_orders;

INSERT INTO exam_practice.sales_from_parquet
SELECT * FROM file('sales_export.parquet', 'Parquet');


-- ─────────────────────────────────────────────
-- 2.5  Transformations during insert
-- ─────────────────────────────────────────────

-- Create a summary table with transformed columns
CREATE TABLE IF NOT EXISTS exam_practice.sales_summary
(
    order_id          UInt32,
    customer_id       LowCardinality(String),
    product_name_upper String,              -- uppercase product name
    category          LowCardinality(String),
    total_amount      Decimal(12, 2),       -- quantity * unit_price
    order_month       Date,                 -- truncated to month
    shipping_country  LowCardinality(String),
    is_returned       UInt8
)
ENGINE = MergeTree()
ORDER BY (order_month, category, order_id);

-- Insert with transformations
INSERT INTO exam_practice.sales_summary
SELECT
    order_id,
    customer_id,
    upper(product_name) AS product_name_upper,      -- transform: uppercase
    category,
    toDecimal64(quantity * unit_price, 2) AS total_amount,  -- transform: compute total
    toStartOfMonth(order_date) AS order_month,       -- transform: truncate date
    shipping_country,
    is_returned
FROM exam_practice.sales_orders;

-- Verify
SELECT * FROM exam_practice.sales_summary LIMIT 5;


-- ─────────────────────────────────────────────
-- 2.6  Insert from one table into another
-- ─────────────────────────────────────────────

-- Create a table for "Electronics only" orders
CREATE TABLE IF NOT EXISTS exam_practice.electronics_orders AS exam_practice.sales_orders;

INSERT INTO exam_practice.electronics_orders
SELECT *
FROM exam_practice.sales_orders
WHERE category = 'Electronics';

SELECT count() AS electronics_count FROM exam_practice.electronics_orders;


-- ─────────────────────────────────────────────
-- 2.7  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 2.A:
-- Create a new table and insert data from the events.tsv in MinIO,
-- but only for 'purchase' events. Add a column 'event_date' (Date)
-- transformed from event_timestamp during the insert.

-- CHALLENGE 2.B:
-- Export the web_events table to a CSV file named events_export.csv
-- Then re-import it into a new table called exam_practice.events_reimported.

-- CHALLENGE 2.C:
-- Insert data from sales_orders into a new table, but replace
-- country names with country codes using the country_dict dictionary.
