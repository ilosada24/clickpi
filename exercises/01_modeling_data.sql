-- ============================================================
-- EXERCISE 1: MODELING DATA
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ Create a new database
--   ✓ Create tables matching file formats / criteria
--   ✓ Choose efficient data types
--   ✓ Define efficient primary keys
--   ✓ Define and query a Dictionary
-- ============================================================

-- ─────────────────────────────────────────────
-- 1.1  Create a new database
-- ─────────────────────────────────────────────

CREATE DATABASE IF NOT EXISTS exam_practice;

-- ─────────────────────────────────────────────
-- 1.2  Create tables with efficient data types
-- ─────────────────────────────────────────────

-- Sales orders table – optimised for queries that filter by
-- (order_date, category, shipping_country)
CREATE TABLE IF NOT EXISTS exam_practice.sales_orders
(
    order_id          UInt32,
    customer_id       LowCardinality(String),   -- few unique values → LowCardinality
    product_name      String,
    category          LowCardinality(String),
    quantity          UInt16,
    unit_price        Decimal(10, 2),            -- exact monetary values
    order_date        DateTime,
    shipping_country  LowCardinality(String),
    payment_method    LowCardinality(String),
    is_returned       UInt8                      -- boolean as 0/1
)
ENGINE = MergeTree()
PRIMARY KEY (order_date, category, shipping_country)
ORDER BY (order_date, category, shipping_country, order_id);

-- TIP: The PRIMARY KEY defines the sparse index stored in memory.
-- ORDER BY can include additional columns for uniqueness.
-- Choose PK columns based on the most common WHERE / GROUP BY patterns.


-- Web events table – optimised for queries by
-- (event_timestamp, event_type, country)
CREATE TABLE IF NOT EXISTS exam_practice.web_events
(
    event_id          UInt32,
    user_id           String,
    event_type        LowCardinality(String),    -- page_view, click, ...
    page_url          String,
    referrer          Nullable(String),           -- can be empty
    device_type       LowCardinality(String),
    browser           LowCardinality(String),
    country           LowCardinality(String),
    event_timestamp   DateTime,
    session_id        String,
    duration_ms       UInt32
)
ENGINE = MergeTree()
PRIMARY KEY (event_timestamp, event_type, country)
ORDER BY (event_timestamp, event_type, country, event_id);


-- ─────────────────────────────────────────────
-- 1.3  Efficient primary key design exercise
-- ─────────────────────────────────────────────

-- SCENARIO: You need a table for IoT sensor readings.
-- Queries will commonly filter by:
--   • sensor_id (exact match)
--   • timestamp range (BETWEEN)
-- And sometimes aggregate by region.

-- EXERCISE: Fill in the PRIMARY KEY and ORDER BY.
-- Think about which column should come first in the key.

CREATE TABLE IF NOT EXISTS exam_practice.sensor_readings
(
    sensor_id    UInt32,
    region       LowCardinality(String),
    reading      Float64,
    unit         LowCardinality(String),
    recorded_at  DateTime
)
ENGINE = MergeTree()
-- ANSWER: sensor_id first (equality), then recorded_at (range)
PRIMARY KEY (sensor_id, recorded_at)
ORDER BY (sensor_id, recorded_at);


-- ─────────────────────────────────────────────
-- 1.4  Dictionaries
-- ─────────────────────────────────────────────

-- First, create the source table for the dictionary
CREATE TABLE IF NOT EXISTS exam_practice.country_info
(
    country_code  String,
    country_name  String,
    continent     String,
    population    UInt64
)
ENGINE = MergeTree()
ORDER BY country_code;

-- Insert reference data
INSERT INTO exam_practice.country_info VALUES
    ('US', 'United States', 'North America', 331000000),
    ('CA', 'Canada', 'North America', 38000000),
    ('UK', 'United Kingdom', 'Europe', 67000000),
    ('DE', 'Germany', 'Europe', 83000000),
    ('FR', 'France', 'Europe', 67000000),
    ('AU', 'Australia', 'Oceania', 26000000),
    ('JP', 'Japan', 'Asia', 125000000),
    ('IT', 'Italy', 'Europe', 59000000),
    ('ES', 'Spain', 'Europe', 47000000),
    ('BR', 'Brazil', 'South America', 214000000),
    ('MX', 'Mexico', 'North America', 129000000),
    ('KR', 'South Korea', 'Asia', 52000000),
    ('IN', 'India', 'Asia', 1400000000),
    ('NL', 'Netherlands', 'Europe', 17000000),
    ('SE', 'Sweden', 'Europe', 10000000),
    ('PL', 'Poland', 'Europe', 38000000),
    ('TW', 'Taiwan', 'Asia', 24000000),
    ('SG', 'Singapore', 'Asia', 6000000),
    ('PT', 'Portugal', 'Europe', 10000000),
    ('AT', 'Austria', 'Europe', 9000000),
    ('CH', 'Switzerland', 'Europe', 9000000),
    ('DK', 'Denmark', 'Europe', 6000000),
    ('NO', 'Norway', 'Europe', 5000000),
    ('FI', 'Finland', 'Europe', 6000000),
    ('BE', 'Belgium', 'Europe', 12000000);

-- Create a dictionary from the table
CREATE DICTIONARY IF NOT EXISTS exam_practice.country_dict
(
    country_code  String,
    country_name  String,
    continent     String,
    population    UInt64
)
PRIMARY KEY country_code
SOURCE(CLICKHOUSE(
    DB 'exam_practice'
    TABLE 'country_info'
    USER 'developer'
    PASSWORD 'clickpass'
))
LAYOUT(HASHED())
LIFETIME(MIN 300 MAX 600);

-- ─── Query the dictionary ───
-- Using dictGet:
SELECT
    dictGet('exam_practice.country_dict', 'country_name', 'US') AS name,
    dictGet('exam_practice.country_dict', 'continent', 'US') AS continent,
    dictGetUInt64('exam_practice.country_dict', 'population', 'JP') AS japan_pop;

-- Using dictHas:
SELECT dictHas('exam_practice.country_dict', 'XX') AS exists_XX;


-- ─────────────────────────────────────────────
-- 1.5  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 1.A:
-- Create a table called `exam_practice.user_profiles` with columns:
--   user_id (UInt32), username (String), email (String),
--   signup_date (Date), country_code (FixedString(2)),
--   subscription_tier (Enum8('free'=0, 'basic'=1, 'premium'=2))
-- Choose a good primary key for queries that filter by signup_date and country.

-- CHALLENGE 1.B:
-- Create a dictionary called `exam_practice.product_dict` from a table,
-- mapping product_id → (product_name, category, base_price).
-- Write a query using dictGet to look up a product.
