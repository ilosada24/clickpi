-- ============================================================
-- EXERCISE 5: DEDUPLICATION AND MUTATIONS
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ Lightweight DELETE and ALTER TABLE ... UPDATE mutations
--   ✓ ReplacingMergeTree for upserts
--   ✓ CollapsingMergeTree for frequent updates
--   ✓ VersionedCollapsingMergeTree
--   ✓ TTL: column masking, row expiration, TTL MOVE to S3/MinIO
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 5.1  Lightweight DELETE
-- ─────────────────────────────────────────────

-- Lightweight deletes mark rows as deleted without rewriting parts
-- immediately. The rows are cleaned up during merges.

-- Check how many returned orders exist
SELECT count() FROM exam_practice.sales_orders WHERE is_returned = 1;

-- Delete returned orders using lightweight delete
DELETE FROM exam_practice.sales_orders WHERE is_returned = 1;

-- Verify (rows should be gone immediately from query results)
SELECT count() FROM exam_practice.sales_orders WHERE is_returned = 1;

-- Delete a specific order by ID
DELETE FROM exam_practice.sales_orders WHERE order_id = 9999;

-- NOTE: Lightweight DELETE uses ALTER TABLE ... DELETE under the hood
-- but is simpler syntax. The traditional approach:
-- ALTER TABLE exam_practice.sales_orders DELETE WHERE order_id = 9999;

-- You can also use ALTER TABLE ... UPDATE for mutations:
ALTER TABLE exam_practice.sales_orders
    UPDATE payment_method = 'debit_card'
    WHERE payment_method = 'bank_transfer';

-- Check mutation progress
SELECT * FROM system.mutations
WHERE database = 'exam_practice' AND table = 'sales_orders'
ORDER BY create_time DESC
LIMIT 5;


-- ─────────────────────────────────────────────
-- 5.2  ReplacingMergeTree – Upsert Strategy
-- ─────────────────────────────────────────────

-- ReplacingMergeTree keeps only the latest version of each row  
-- (identified by ORDER BY key), replacing older versions on merge.

-- Scenario: User profile data that gets updated frequently.

CREATE TABLE IF NOT EXISTS exam_practice.user_profiles
(
    user_id         UInt32,
    username        String,
    email           String,
    subscription    LowCardinality(String),
    last_login      DateTime,
    login_count     UInt32,
    updated_at      DateTime    -- version column
)
ENGINE = ReplacingMergeTree(updated_at)   -- keep row with latest updated_at
ORDER BY user_id;

-- Insert initial data
INSERT INTO exam_practice.user_profiles VALUES
    (1, 'alice',   'alice@example.com',   'premium', '2024-01-01 10:00:00', 50, '2024-01-01 10:00:00'),
    (2, 'bob',     'bob@example.com',     'free',    '2024-01-02 09:00:00', 12, '2024-01-02 09:00:00'),
    (3, 'charlie', 'charlie@example.com', 'basic',   '2024-01-03 08:00:00', 30, '2024-01-03 08:00:00'),
    (4, 'diana',   'diana@example.com',   'premium', '2024-01-04 11:00:00', 88, '2024-01-04 11:00:00'),
    (5, 'eve',     'eve@example.com',     'free',    '2024-01-05 14:00:00', 5,  '2024-01-05 14:00:00');

-- "Update" alice's subscription (insert new version with later updated_at)
INSERT INTO exam_practice.user_profiles VALUES
    (1, 'alice', 'alice.new@example.com', 'basic', '2024-02-15 10:00:00', 65, '2024-02-15 10:00:00');

-- "Update" bob's login count
INSERT INTO exam_practice.user_profiles VALUES
    (2, 'bob', 'bob@example.com', 'premium', '2024-02-20 09:00:00', 25, '2024-02-20 09:00:00');

-- Before merge, both old and new rows exist:
SELECT * FROM exam_practice.user_profiles ORDER BY user_id, updated_at;

-- IMPORTANT: Use FINAL to get deduplicated results without waiting for merge
SELECT * FROM exam_practice.user_profiles FINAL ORDER BY user_id;

-- Force merge to physically remove old rows
OPTIMIZE TABLE exam_practice.user_profiles FINAL;

-- Now only the latest versions remain
SELECT * FROM exam_practice.user_profiles ORDER BY user_id;

-- ─── Key points about ReplacingMergeTree ───
-- 1. Deduplication happens on ORDER BY columns (not PRIMARY KEY)
-- 2. The version column determines which row to keep (max wins)
-- 3. Without FINAL, queries may return duplicates
-- 4. OPTIMIZE TABLE FINAL forces immediate dedup (expensive!)
-- 5. In production, prefer using FINAL in SELECT queries


-- ─────────────────────────────────────────────
-- 5.3  CollapsingMergeTree – Frequent Updates
-- ─────────────────────────────────────────────

-- CollapsingMergeTree uses a "sign" column to cancel out rows.
-- Insert a row with sign=1 to add it, and sign=-1 to logically delete it.
-- To "update" a row: insert sign=-1 (cancel old) + sign=1 (new values).

-- Scenario: Real-time session tracking with frequent status updates.

CREATE TABLE IF NOT EXISTS exam_practice.active_sessions
(
    session_id    String,
    user_id       UInt32,
    start_time    DateTime,
    page_count    UInt32,
    total_time_ms UInt64,
    last_page     String,
    sign          Int8       -- 1 = active row, -1 = cancelled row
)
ENGINE = CollapsingMergeTree(sign)
ORDER BY (session_id);

-- Insert initial sessions (sign = 1)
INSERT INTO exam_practice.active_sessions VALUES
    ('S-A001', 101, '2024-02-01 10:00:00', 1, 0,     '/home',     1),
    ('S-A002', 102, '2024-02-01 10:05:00', 1, 0,     '/home',     1),
    ('S-A003', 103, '2024-02-01 10:10:00', 1, 0,     '/products', 1);

-- User 101 navigates to a new page → "update" the session:
-- Step 1: Cancel the old row (sign = -1, same values)
-- Step 2: Insert the new row (sign = 1, updated values)
INSERT INTO exam_practice.active_sessions VALUES
    ('S-A001', 101, '2024-02-01 10:00:00', 1, 0,     '/home',     -1),   -- cancel old
    ('S-A001', 101, '2024-02-01 10:00:00', 2, 45000, '/products',  1);   -- new state

-- User 101 navigates again
INSERT INTO exam_practice.active_sessions VALUES
    ('S-A001', 101, '2024-02-01 10:00:00', 2, 45000, '/products', -1),   -- cancel old
    ('S-A001', 101, '2024-02-01 10:00:00', 3, 120000, '/checkout', 1);   -- new state

-- Before merge, all rows are visible:
SELECT * FROM exam_practice.active_sessions ORDER BY session_id, sign;

-- CORRECT way to query CollapsingMergeTree (handles un-merged data):
SELECT
    session_id,
    any(user_id) AS user_id,
    min(start_time) AS start_time,
    sum(page_count * sign) AS page_count,
    sum(total_time_ms * sign) AS total_time_ms,
    argMax(last_page, sign) AS last_page
FROM exam_practice.active_sessions
GROUP BY session_id
HAVING sum(sign) > 0     -- only sessions that haven't been fully cancelled
ORDER BY session_id;

-- Force merge to collapse rows
OPTIMIZE TABLE exam_practice.active_sessions FINAL;

-- After merge, cancelled rows are physically removed
SELECT * FROM exam_practice.active_sessions ORDER BY session_id;

-- ─── Using FINAL with CollapsingMergeTree ───
-- FINAL also works but can be slower on large tables:
SELECT * FROM exam_practice.active_sessions FINAL
ORDER BY session_id;


-- ─────────────────────────────────────────────
-- 5.4  VersionedCollapsingMergeTree (bonus)
-- ─────────────────────────────────────────────

-- VersionedCollapsingMergeTree adds a version column to handle
-- out-of-order inserts correctly.

CREATE TABLE IF NOT EXISTS exam_practice.versioned_sessions
(
    session_id    String,
    user_id       UInt32,
    page_count    UInt32,
    total_time_ms UInt64,
    sign          Int8,
    version       UInt32
)
ENGINE = VersionedCollapsingMergeTree(sign, version)
ORDER BY (session_id);

-- Version 1: initial state
INSERT INTO exam_practice.versioned_sessions VALUES
    ('VS-001', 201, 1, 0, 1, 1);

-- Version 2: updated state (cancel v1, add v2)
INSERT INTO exam_practice.versioned_sessions VALUES
    ('VS-001', 201, 1, 0, -1, 1),       -- cancel version 1
    ('VS-001', 201, 3, 90000, 1, 2);      -- insert version 2

-- Even if inserted out of order, version handles it correctly
SELECT
    session_id,
    sum(page_count * sign) AS pages,
    sum(total_time_ms * sign) AS time_ms
FROM exam_practice.versioned_sessions
GROUP BY session_id
HAVING sum(sign) > 0;


-- ─────────────────────────────────────────────
-- 5.5  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 5.A:
-- Using the sales_orders table, perform a lightweight delete to remove
-- all orders with quantity = 1 AND unit_price < 15.
-- Verify the count before and after.

-- CHALLENGE 5.B:
-- Create a ReplacingMergeTree table for product inventory tracking.
-- Columns: product_id, product_name, stock_quantity, warehouse, updated_at
-- Insert initial stock, then "update" stock quantities by inserting
-- new rows. Use FINAL to verify only latest values show.

-- CHALLENGE 5.C:
-- Create a CollapsingMergeTree table for tracking shopping cart items.
-- Columns: cart_id, user_id, product_id, quantity, sign
-- Simulate a user adding items, changing quantity, and removing items.
-- Write the correct GROUP BY query to get the final cart state.

-- CHALLENGE 5.D:
-- Given the user_profiles ReplacingMergeTree table, insert 3 updates
-- for user_id=3 (charlie) at different times. Demonstrate that FINAL
-- returns only the latest version. Then OPTIMIZE and verify.


-- ─────────────────────────────────────────────
-- 5.6  TTL (Time-to-Live)
-- ─────────────────────────────────────────────

-- TTL lets ClickHouse automatically expire or move data based on a time expression.
-- Three forms: column TTL (mask value), row TTL (delete row), TTL MOVE (tier to disk).
-- TTL is evaluated lazily — data is cleaned at merge time, or via OPTIMIZE / MATERIALIZE TTL.


-- ── 5.6.1  Column TTL ──

-- Column TTL replaces a column's value with its type default ('' for String,
-- 0 for numeric) after the expression becomes true. Useful for GDPR masking.

CREATE TABLE IF NOT EXISTS exam_practice.user_activity_ttl
(
    user_id      UInt32,
    email        String    TTL signup_date + INTERVAL 90 DAY,  -- masked after 90 days
    action       LowCardinality(String),
    signup_date  Date,
    event_time   DateTime
)
ENGINE = MergeTree()
ORDER BY (user_id, event_time);

INSERT INTO exam_practice.user_activity_ttl VALUES
    (1, 'alice@example.com', 'login',  '2020-01-01', '2020-01-01 10:00:00'),
    (2, 'bob@example.com',   'signup', '2021-06-15', '2021-06-15 09:00:00'),
    (3, 'carol@example.com', 'login',  toDate(now()) - 1, now());   -- recent, won't expire

SELECT user_id, email, signup_date FROM exam_practice.user_activity_ttl;
-- carol's email is retained; alice and bob are candidates for TTL

-- Force TTL evaluation (normally happens during background merges):
OPTIMIZE TABLE exam_practice.user_activity_ttl FINAL;

SELECT user_id, email FROM exam_practice.user_activity_ttl;
-- alice and bob's email columns should now be '' (empty string)


-- ── 5.6.2  Row TTL (DELETE) ──

-- Row TTL deletes entire rows after the expression becomes true.
-- TTL DELETE is the default action when no TO DISK / TO VOLUME is specified.

CREATE TABLE IF NOT EXISTS exam_practice.web_sessions_ttl
(
    session_id   String,
    user_id      UInt32,
    event_time   DateTime,
    page_url     String,
    duration_ms  UInt32
)
ENGINE = MergeTree()
ORDER BY (session_id, event_time)
TTL event_time + INTERVAL 30 DAY DELETE;   -- rows expire 30 days after event_time

INSERT INTO exam_practice.web_sessions_ttl VALUES
    ('S-TTL1', 101, now() - INTERVAL 60 DAY, '/home',     1200),   -- expired
    ('S-TTL2', 102, now() - INTERVAL 10 DAY, '/products',  800),   -- not yet expired
    ('S-TTL3', 103, now(),                   '/checkout', 5000);   -- fresh

SELECT session_id, event_time FROM exam_practice.web_sessions_ttl;

OPTIMIZE TABLE exam_practice.web_sessions_ttl FINAL;

-- Only S-TTL2 and S-TTL3 should remain:
SELECT session_id, event_time FROM exam_practice.web_sessions_ttl;


-- ── 5.6.3  TTL MOVE to MinIO (S3 tiering) ──

-- TTL MOVE keeps recent data on fast local disk and automatically moves
-- cold data to object storage (MinIO / S3) once the TTL expression fires.
-- The s3_minio disk is pre-configured in config.d/s3_storage.xml.

-- Verify the disk is available:
SELECT name, type FROM system.disks;

CREATE TABLE IF NOT EXISTS exam_practice.orders_tiered
(
    order_id     UInt32,
    customer_id  LowCardinality(String),
    order_date   DateTime,
    product_name String,
    unit_price   Decimal(10, 2)
)
ENGINE = MergeTree()
ORDER BY (order_date, order_id)
TTL order_date + INTERVAL 60 DAY TO DISK 's3_minio';
-- Parts older than 60 days are moved to the MinIO disk at merge time.

-- NOTE: In production, prefer TO VOLUME 'cold' in a tiered storage policy
-- (hot + cold volumes). TO DISK names the disk directly and is used here
-- because the existing s3_policy is a single-disk policy.

INSERT INTO exam_practice.orders_tiered
SELECT order_id, customer_id, order_date, product_name, unit_price
FROM exam_practice.sales_orders;

-- Force TTL evaluation immediately (instead of waiting for a background merge):
ALTER TABLE exam_practice.orders_tiered MATERIALIZE TTL;

-- Check which disk each part landed on:
SELECT name, disk_name, rows, formatReadableSize(bytes_on_disk) AS size
FROM system.parts
WHERE database = 'exam_practice' AND table = 'orders_tiered' AND active = 1;
-- Parts with old order_date should show disk_name = 's3_minio'.


-- ── 5.6.4  Modifying and removing TTL ──

-- Add or change a TTL on an existing table:
ALTER TABLE exam_practice.web_sessions_ttl
    MODIFY TTL event_time + INTERVAL 90 DAY DELETE;

-- Remove TTL entirely:
ALTER TABLE exam_practice.web_sessions_ttl
    REMOVE TTL;

-- Verify via system.tables (engine_full shows the TTL clause):
SELECT name, engine_full
FROM system.tables
WHERE database = 'exam_practice'
  AND name IN ('web_sessions_ttl', 'orders_tiered');


-- CHALLENGE 5.E:
-- Create table exam_practice.audit_log
--   (log_id UInt32, user_id UInt32, action String, logged_at DateTime)
-- Add a row-level TTL so logs older than 7 days are deleted.
-- Insert a mix of recent rows and rows from 2 weeks ago.
-- OPTIMIZE TABLE ... FINAL and verify the old rows are gone.
-- Then ALTER TABLE ... REMOVE TTL and confirm via system.tables.
