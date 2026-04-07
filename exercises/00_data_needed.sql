-- ============================================================
-- EXERCISE 00: REAL WORLD DATASETS
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Testing primary keys, sparse indexes, and specialized engines 
-- (like ReplacingMergeTree or CollapsingMergeTree) requires real, 
-- high-volume datasets. 
--
-- This file contains official datasets recommended by ClickHouse.
-- You can query or insert these directly from public S3 buckets 
-- using your Docker setup without downloading them manually!
-- ============================================================

CREATE DATABASE IF NOT EXISTS real_world_data;
USE real_world_data;

-- ─────────────────────────────────────────────
-- 1. NYC Taxi Trip Data (1.5+ Billion Rows total, loading 10M)
-- ─────────────────────────────────────────────
-- Best for: Testing MergeTree composite primary keys, Time-Series 
-- partitioning, and Materialized Views.

CREATE TABLE IF NOT EXISTS trips 
(
    vendor_id String, 
    pickup_datetime DateTime, 
    dropoff_datetime DateTime, 
    passenger_count UInt8, 
    trip_distance Float32, 
    pickup_longitude Float32, 
    pickup_latitude Float32, 
    dropoff_longitude Float32, 
    dropoff_latitude Float32, 
    payment_type String, 
    tip_amount Float32, 
    total_amount Float32
) ENGINE = MergeTree() 
ORDER BY (pickup_datetime, passenger_count);

-- Tip: Notice how fast this streams locally!
INSERT INTO trips 
SELECT * FROM s3('https://datasets-documentation.s3.eu-west-3.amazonaws.com/nyc-taxi/trips_*.gz', 'CSVWithNames') 
LIMIT 10000000;


-- ─────────────────────────────────────────────
-- 2. GitHub Events (1+ Billion Rows total, loading 5M)
-- ─────────────────────────────────────────────
-- Best for: JSON parsing, Arrays, and testing ReplacingMergeTree 
-- or CollapsingMergeTree. You can simulate an update pipeline 
-- where an issue's "state" changes, deduplicating by issue_id.

CREATE TABLE IF NOT EXISTS github_events 
(
    file_time DateTime, 
    event_type Enum8('CommitCommentEvent'=1, 'CreateEvent'=2, 'DeleteEvent'=3, 'ForkEvent'=4, 'GollumEvent'=5, 'IssueCommentEvent'=6, 'IssuesEvent'=7, 'MemberEvent'=8, 'PublicEvent'=9, 'PullRequestEvent'=10, 'PullRequestReviewCommentEvent'=11, 'PushEvent'=12, 'ReleaseEvent'=13, 'SponsorshipEvent'=14, 'WatchEvent'=15, 'GistEvent'=16, 'FollowEvent'=17, 'DownloadEvent'=18, 'PullRequestReviewEvent'=19, 'ForkApplyEvent'=20, 'Event'=21, 'TeamAddEvent'=22), 
    actor_login LowCardinality(String), 
    repo_name LowCardinality(String), 
    created_at DateTime, 
    updated_at DateTime
) ENGINE = ReplacingMergeTree(updated_at)
ORDER BY (repo_name, created_at);

INSERT INTO github_events 
SELECT * FROM s3('https://datasets-documentation.s3.eu-west-3.amazonaws.com/github/commits/github_events_*.csv.gz', 'CSVWithNames') 
LIMIT 5000000;


-- ─────────────────────────────────────────────
-- 3. UK Property Price Paid (30 Million Rows)
-- ─────────────────────────────────────────────
-- Best for: Dictionaries, Joins, and basic MergeTree design.
-- Every property transaction in the UK since 1995.

CREATE TABLE IF NOT EXISTS uk_price_paid 
(
    price UInt32, 
    date Date, 
    postcode1 LowCardinality(String), 
    postcode2 LowCardinality(String), 
    type Enum8('terraced' = 1, 'semi-detached' = 2, 'detached' = 3, 'flat' = 4, 'other' = 0), 
    is_new UInt8, 
    duration Enum8('freehold' = 1, 'leasehold' = 2, 'unknown' = 0), 
    addr1 String, 
    addr2 String, 
    street LowCardinality(String), 
    locality LowCardinality(String), 
    town LowCardinality(String), 
    district LowCardinality(String), 
    county LowCardinality(String)
) ENGINE = MergeTree 
ORDER BY (postcode1, postcode2, date);

INSERT INTO uk_price_paid 
SELECT * FROM s3('https://datasets-documentation.s3.eu-west-3.amazonaws.com/uk-house-prices/uk_price_paid.csv', 'CSVWithNames');


-- ─────────────────────────────────────────────
-- 4. ClickHouse's Built-in Data Generation
-- ─────────────────────────────────────────────
-- Best for: Benchmarking extreme ingestion speeds or massive joins
-- without using external network bandwidth.

-- Creates 10 million rows of random structured data instantly
CREATE TABLE IF NOT EXISTS random_data AS
SELECT * FROM generateRandom('id UInt64, user_tag String, score Float32', 1, 10, 10) 
LIMIT 10000000;

-- Verify it worked
SELECT count() FROM random_data;
