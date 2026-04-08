# ClickHouse Certified Developer: Mock Exam Practice

This mock exam presents scenario-based questions mapped directly to the official study guide. Use your local ClickPi environment to solve these exercises. Try to complete them in a terminal via `clickhouse-client` to simulate the real exam environment.

---

## 1. Modeling Data

**Scenario**: You are tasked with modeling a new analytics database for an e-learning platform.

### Task 1.1: Create a Database
Create a new database named `elearning_exam`.

### Task 1.2 & 1.3: Create tables & choose efficient data types
Create a table named `course_completions` inside the `elearning_exam` database. 
It must store the following data:
- A unique event identifier (a standard 128-bit UUID).
- The ID of the user (numeric, typically up to 10 million).
- The course ID (string, e.g., "CS-101"). There are only about 500 unique courses.
- The date and exact time the course was completed.
- A score from 0.00 to 100.00 exactly (two decimal places of precision).
- Whether a certificate was issued (true/false).
*Choose the most memory-efficient and performant data types for each of these columns.*

### Task 1.4: Define an efficient Primary Key
For the `course_completions` table, ensure it uses the `MergeTree` engine.
Your analytics team usually queries this data by filtering on the **course ID** first, and then by the **completion date time** range limits. 
*Define the optimal Primary Key and Order By clause for these query patterns.*

### Task 1.5: Define and Query a Dictionary
You are given a reference table containing course category mappings:
```sql
CREATE TABLE elearning_exam.course_categories (
    course_id String,
    category_name String
) ENGINE = MergeTree() ORDER BY course_id;
INSERT INTO elearning_exam.course_categories VALUES ('CS-101', 'Computer Science'), ('ENG-101', 'Languages');
```
Create a hashed Dictionary named `course_cat_dict` that maps `course_id` (Primary Key) to `category_name`, pointing to the `course_categories` table. Then, write a `SELECT` query that uses a dictionary function to retrieve the category for course 'CS-101'.

---

## 2. Inserting Data

**Scenario**: The data engineering team has dumped raw files into your storage locations. You need to ingest them.

### Task 2.1 & 2.3: Insert a local CSV/TSV file
Assume there is a local file inside `/var/lib/clickhouse/user_files/users.csv` with fields `user_id, username`. Write the SQL query to insert data directly from this CSV file into a table named `elearning_exam.users`. (You don't need to actually have the file, just write out the correct `INSERT INTO ... SELECT * FROM file(...)` syntax).

### Task 2.2: Insert a file from cloud storage
Write the SQL query to read from a Parquet file hosted in MinIO at `http://minio:9000/clickhouse-imports/historical_data.parquet` and insert it into `course_completions`. Assume credentials are user: `minioadmin` and password: `minioadmin123`.

### Task 2.4: Minor transformations during ingestion
You need to insert data from a local JSONEachRow file `events.json` into a table `cleaned_events`, but the raw file provides a `timestamp_string` like `"2024-05-01 12:00:00"`. Write an `INSERT WITH SELECT` that converts `timestamp_string` to a proper DateTime column named `event_time` as it's being inserted.

### Task 2.5: Insert data from one table to another
Create a new table named `elearning_exam.cs_completions`. Insert all records from `course_completions` where the `course_id` starts with the prefix `'CS-'` into this new table.

---

## 3. Analyzing Data

**Scenario**: Generate analytics reports for the product team based on the data imported.

### Task 3.1: Criteria-based query
Write a query to find all users in `course_completions` who scored greater than 90.00 and received a certificate, returning the top 10 users ordered by completion date (most recent first).

### Task 3.2: Regular Functions
Write a query against `course_completions` that computes a new column `completion_month`, which truncates the completion datetime to the beginning of the month. Also extract the suffix of the `course_id` (e.g., getting '101' out of 'CS-101') using string functions.

### Task 3.3: Aggregate Functions
Write a query to find the following statistics overall for `course_completions`:
- The exact sum of all scores.
- The average score.
- The 95th percentile (quantile) of the score.
- The exact number of unique users (without using approximations).

### Task 3.4: GROUP BY buckets
Write a query that computes the total number of course completions and the average score, *grouped by course ID and by the week of completion*.

### Task 3.5: Window Functions
The product team wants a report showing the **top 2 users by score within each course**.
Write a query that:
1. Computes total score per `user_id` per `course_id`.
2. Ranks users within each course by total score (descending).
3. Returns only rank 1 and rank 2.

*Hint: Use `ROW_NUMBER()` in a subquery, then filter the outer query on `rn <= 2`.*

### Task 3.6: Array Functions
Write a query against `course_completions` that:
1. Groups all `score` values per `course_id` into an array using `groupArray`.
2. Filters the array to keep only scores above 90 using `arrayFilter`.
3. Computes the count of such high scores using `length`.

---

## 4. Optimizing Query Performance

**Scenario**: Your raw tables are growing massive, and dashboards are slowing down.

### Task 4.1: Materialized View (Non-aggregation)
You frequently query just the completions where `score = 100` (Perfect scores). Create a Materialized View named `perfect_scores_mv` that automatically filters and stores only records from `course_completions` where the score is 100.

### Task 4.2: Aggregating/Summing MergeTree Materialized View
Dashboards require knowing the sum of certificates issued and the total score accumulated per course, per day. 
Create the target table using `SummingMergeTree` and then create a Materialized View named `daily_course_stats_mv` that aggregates these metrics from `course_completions` on the fly. 

### Task 4.3: Projections
The primary key of `course_completions` is optimized for finding data by `course_id`. However, another team frequently filters by `user_id`. Add a projection to the `course_completions` table that orders the data by `user_id` to speed up these queries, and materialize it.

### Task 4.4: Skipping Index
Users often search the `course_completions` table by specific decimal `score` ranges. Define a `minmax` skipping index on the `score` column using a granularity of 4, and materialize it.

### Task 4.5: PREWHERE
You have a large `course_completions` table and the following query:
```sql
SELECT user_id, score FROM course_completions
WHERE course_id = 'CS-101' AND score > 90;
```
Rewrite this query using `PREWHERE` to minimize the data read. Which column should go in `PREWHERE` and why?

### Task 4.6: EXPLAIN and Partition Pruning
Create a version of `course_completions` with `PARTITION BY toYYYYMM(completed_at)`. Then write an `EXPLAIN INDEXES = 1` query that filters by a single month's date range. Identify in the output how many partitions are scanned. Explain what changes if you remove the date filter.

---

## 5. Deduplication and Mutations

**Scenario**: Handling data updates and GDPR compliance.

### Task 5.1: Lightweight Delete
A user with ID `999` has requested account deletion. Perform a lightweight delete to remove all their records from `course_completions`.

### Task 5.2: Upsert Strategy (ReplacingMergeTree)
You have a table `user_profiles` showing their current level and experience points. The data source sends complete snapshot rows to update existing users. 
Create `user_profiles` using the `ReplacingMergeTree` engine. Determine the appropriate versioning column to ensure late-arriving older data does not overwrite newer data.

### Task 5.3: Frequent Updates (CollapsingMergeTree)
You track active video watch sessions with a `video_sessions` table. The status changes frequently (play, pause, stop). 
Define a `CollapsingMergeTree` table that uses a `sign` column (-1, 1). Demonstrate how you would write an `INSERT` statement to "cancel" a previous state and "add" a new state when a user pauses their video.

---

## 6. Joins, CTEs, and TTL

**Scenario**: The platform needs cross-table reporting and automated data lifecycle.

### Task 6.1: INNER JOIN
You have a `users` table with `user_id` and `username`, and a `course_completions` table. Write an INNER JOIN query that returns the `username`, `course_id`, and `score` for every completion. Only return users who have at least one completion.

### Task 6.2: LEFT JOIN + anti-join
Write a query returning all users from `elearning_exam.users`, along with their most recent `completed_at` from `course_completions`. For users who have never completed a course, the date should be absent (type default or NULL). Then filter to return **only users who have never completed any course**.

### Task 6.3: CTE pipeline
Using only CTEs (no subqueries), write a query that:
1. Computes total completions per `course_id`.
2. Ranks courses by total completions (descending).
3. Returns only the top 3 courses.

### Task 6.4: ANY vs ALL
Explain (one sentence each) the difference between `ANY LEFT JOIN` and `ALL LEFT JOIN` in ClickHouse. Then write both versions joining `users` to `course_completions`. Count the rows returned by each query and explain the difference.

### Task 6.5: TTL (GDPR compliance)
Create a table `elearning_exam.user_consent_log (user_id UInt32, consent_type String, recorded_at DateTime)` that:
- Clears the `consent_type` column value (sets it to `''`) 1 year after `recorded_at` (column TTL).
- Deletes the entire row 2 years after `recorded_at` (row TTL).

Write the `CREATE TABLE` statement and a `system.tables` query to verify the TTL is set.

---

## 7. Access Control

**Scenario**: Your platform is onboarding new team members with different access needs.

### Task 7.1: Create Users and Roles
Create a user `intern` with password `intern_pass` and a role `intern_role` that has SELECT-only access to the `elearning_exam` database. Assign the role and set it as the default role. Write the full DDL statements.

### Task 7.2: Row Policy
The `intern` should only see course completions where `certificate_issued = 1` (they are building a certificate verification tool). Create a row policy on `course_completions` that enforces this restriction for the `intern` user.

### Task 7.3: Quota and Settings Profile
Create a quota limiting the `intern` to 30 queries per hour and 1M rows read per hour. Also create a settings profile that enforces `readonly = 1` and `max_memory_usage = 500000000` (500 MB). Apply both to the `intern` user.

---

## 8. Replication and Sharding

**Scenario**: You are designing the production deployment for the e-learning analytics platform across a 3-shard, 2-replica cluster named `elearning_cluster`.

### Task 8.1: ReplicatedMergeTree DDL
Write the `CREATE TABLE` statement for a `ReplicatedMergeTree` version of `course_completions` using standard ZooKeeper path conventions and macros. Include `ON CLUSTER`.

### Task 8.2: Distributed Table
Write the `CREATE TABLE` statement for a Distributed table called `course_completions_dist` that sits on top of the replicated local table from Task 8.1. Use `cityHash64(user_id)` as the sharding key.

### Task 8.3: Conceptual Question
In one sentence each, answer:
1. What happens if you INSERT into a Distributed table vs. directly into a ReplicatedMergeTree table?
2. What does `ON CLUSTER` do and why is it necessary?
3. A replica shows `queue_size = 500` and `active_replicas = 1` out of `total_replicas = 2` in `system.replicas`. What is likely happening?

---

## 9. System Tables and Settings

**Scenario**: Production dashboards are slow and you need to diagnose the issue.

### Task 9.1: Part Analysis
Write a query against `system.parts` that shows, for each table in `elearning_exam`, the number of active parts, total rows, total size on disk, and the compression ratio (uncompressed / compressed). Order by total size descending.

### Task 9.2: Setting Limits
Write a SELECT query against `course_completions` that enforces these limits inline using the `SETTINGS` clause: `max_threads = 2`, `max_memory_usage = 100000000`, `max_execution_time = 5`. Then write the query you would use to find and kill a long-running query from `system.processes`.

---
---

<details>
<summary><b>Click here to view Solutions</b></summary>

### 1. Modeling Data Solutions
```sql
-- 1.1
CREATE DATABASE elearning_exam;

-- 1.2, 1.3 & 1.4
CREATE TABLE elearning_exam.course_completions
(
    event_id UUID,
    user_id UInt32,
    course_id LowCardinality(String),
    completed_at DateTime,
    score Decimal(5, 2),
    certificate_issued UInt8
)
ENGINE = MergeTree()
PRIMARY KEY (course_id, completed_at)
ORDER BY (course_id, completed_at, event_id);

-- 1.5
CREATE DICTIONARY elearning_exam.course_cat_dict
(
    course_id String,
    category_name String
)
PRIMARY KEY course_id
SOURCE(CLICKHOUSE(DB 'elearning_exam' TABLE 'course_categories'))
LAYOUT(HASHED())
LIFETIME(MIN 300 MAX 600);

SELECT dictGet('elearning_exam.course_cat_dict', 'category_name', 'CS-101');
```

### 2. Inserting Data Solutions
```sql
-- 2.1 & 2.3
INSERT INTO elearning_exam.users
SELECT * FROM file('users.csv', 'CSVWithNames');

-- 2.2
INSERT INTO elearning_exam.course_completions
SELECT * FROM s3('http://minio:9000/clickhouse-imports/historical_data.parquet', 'minioadmin', 'minioadmin123', 'Parquet');

-- 2.4
INSERT INTO elearning_exam.cleaned_events
SELECT 
    toDateTime(timestamp_string) AS event_time, 
    user_id 
FROM file('events.json', 'JSONEachRow');

-- 2.5
CREATE TABLE elearning_exam.cs_completions AS elearning_exam.course_completions;

INSERT INTO elearning_exam.cs_completions
SELECT * FROM elearning_exam.course_completions 
WHERE startsWith(course_id, 'CS-');
```

### 3. Analyzing Data Solutions
```sql
-- 3.1 (unchanged)
SELECT user_id, course_id, score
FROM elearning_exam.course_completions
WHERE score > 90.00 AND certificate_issued = 1
ORDER BY completed_at DESC
LIMIT 10;

-- 3.2
SELECT 
    toStartOfMonth(completed_at) AS completion_month,
    substring(course_id, position(course_id, '-') + 1) AS course_number
FROM elearning_exam.course_completions;

-- 3.3
SELECT 
    sum(score) AS total_score_sum,
    avg(score) AS average_score,
    quantile(0.95)(score) AS p95_score,
    uniqExact(user_id) AS total_unique_users
FROM elearning_exam.course_completions;

-- 3.4
SELECT 
    course_id,
    toStartOfWeek(completed_at) AS completion_week,
    count() AS total_completions,
    avg(score) AS avg_score
FROM elearning_exam.course_completions
GROUP BY course_id, completion_week;

-- 3.5
SELECT course_id, user_id, total_score
FROM (
    SELECT
        course_id,
        user_id,
        sum(score) AS total_score,
        ROW_NUMBER() OVER (PARTITION BY course_id ORDER BY sum(score) DESC) AS rn
    FROM elearning_exam.course_completions
    GROUP BY course_id, user_id
)
WHERE rn <= 2
ORDER BY course_id, total_score DESC;

-- 3.6
SELECT
    course_id,
    groupArray(score)                               AS all_scores,
    arrayFilter(s -> s > 90, groupArray(score))     AS high_scores,
    length(arrayFilter(s -> s > 90, groupArray(score))) AS high_score_count
FROM elearning_exam.course_completions
GROUP BY course_id;
```

### 4. Optimizing Query Performance Solutions
```sql
-- 4.1
CREATE TABLE elearning_exam.perfect_scores_target AS elearning_exam.course_completions
ENGINE = MergeTree() ORDER BY (completed_at);

CREATE MATERIALIZED VIEW elearning_exam.perfect_scores_mv 
TO elearning_exam.perfect_scores_target
AS
SELECT * FROM elearning_exam.course_completions WHERE score = 100.00;

-- 4.2
CREATE TABLE elearning_exam.daily_course_stats_target (
    course_id LowCardinality(String),
    stat_date Date,
    total_certs UInt64,
    total_score Decimal(15, 2)
) ENGINE = SummingMergeTree() 
ORDER BY (course_id, stat_date);

CREATE MATERIALIZED VIEW elearning_exam.daily_course_stats_mv 
TO elearning_exam.daily_course_stats_target
AS 
SELECT 
    course_id,
    toDate(completed_at) AS stat_date,
    toUInt64(certificate_issued) AS total_certs,
    score AS total_score
FROM elearning_exam.course_completions;

-- 4.3
ALTER TABLE elearning_exam.course_completions 
ADD PROJECTION user_id_proj (
    SELECT * ORDER BY user_id
);

ALTER TABLE elearning_exam.course_completions MATERIALIZE PROJECTION user_id_proj;

-- 4.4
ALTER TABLE elearning_exam.course_completions 
ADD INDEX score_minmax_idx score TYPE minmax GRANULARITY 4;

ALTER TABLE elearning_exam.course_completions MATERIALIZE INDEX score_minmax_idx;

-- 4.5
-- course_id should go in PREWHERE: it is part of the primary key (low cardinality,
-- high selectivity), so ClickHouse can skip granules using the primary index
-- before reading the score column.
SELECT user_id, score
FROM elearning_exam.course_completions
PREWHERE course_id = 'CS-101'
WHERE score > 90;

-- 4.6
CREATE TABLE elearning_exam.course_completions_partitioned
AS elearning_exam.course_completions
ENGINE = MergeTree()
PARTITION BY toYYYYMM(completed_at)
ORDER BY (course_id, completed_at, event_id);

-- Only the partition for the queried month is scanned:
EXPLAIN INDEXES = 1
SELECT count()
FROM elearning_exam.course_completions_partitioned
WHERE completed_at >= '2024-03-01' AND completed_at < '2024-04-01';

-- Without the date filter, ALL partitions are scanned.
```

### 5. Deduplication and Mutations Solutions
```sql
-- 5.1
DELETE FROM elearning_exam.course_completions WHERE user_id = 999;

-- 5.2
CREATE TABLE elearning_exam.user_profiles (
    user_id UInt32,
    level UInt16,
    xp UInt64,
    updated_at DateTime
) ENGINE = ReplacingMergeTree(updated_at)
ORDER BY user_id;
-- Conceptually, updated_at is the version column that ensures older events arriving late don't overwrite newer events.

-- 5.3
CREATE TABLE elearning_exam.video_sessions (
    session_id String,
    user_id UInt32,
    state String, -- e.g., 'playing', 'paused'
    sign Int8
) ENGINE = CollapsingMergeTree(sign)
ORDER BY session_id;

-- Scenario: Insert a 'playing' state, then cancel it to swap to 'paused'
INSERT INTO elearning_exam.video_sessions VALUES ('S123', 101, 'playing', 1);

-- To update to paused, we cancel the old state and add the new state in the same batch
INSERT INTO elearning_exam.video_sessions VALUES 
    ('S123', 101, 'playing', -1),
    ('S123', 101, 'paused', 1);
```

### 6. Joins, CTEs, and TTL Solutions
```sql
-- 6.1
SELECT u.username, cc.course_id, cc.score
FROM elearning_exam.users AS u
INNER JOIN elearning_exam.course_completions AS cc ON u.user_id = cc.user_id
ORDER BY u.username, cc.score DESC;

-- 6.2
-- All users with their most recent completion (or type-default if none)
SELECT u.user_id, u.username, max(cc.completed_at) AS last_completed
FROM elearning_exam.users AS u
LEFT JOIN elearning_exam.course_completions AS cc ON u.user_id = cc.user_id
GROUP BY u.user_id, u.username;

-- Users who never completed any course (join_use_nulls = 0 default):
SELECT u.user_id, u.username
FROM elearning_exam.users AS u
LEFT JOIN elearning_exam.course_completions AS cc ON u.user_id = cc.user_id
WHERE cc.user_id = 0;   -- 0 is the UInt32 default for unmatched rows

-- 6.3
WITH
completions_per_course AS (
    SELECT course_id, count() AS total_completions
    FROM elearning_exam.course_completions
    GROUP BY course_id
),
ranked_courses AS (
    SELECT
        course_id,
        total_completions,
        ROW_NUMBER() OVER (ORDER BY total_completions DESC) AS rn
    FROM completions_per_course
)
SELECT course_id, total_completions
FROM ranked_courses
WHERE rn <= 3;

-- 6.4
-- ANY LEFT JOIN: each user gets at most 1 completion row (first match found).
-- ALL LEFT JOIN: each user is repeated for every matching completion row.

-- ANY version (fewer rows):
SELECT u.user_id, u.username, cc.course_id
FROM elearning_exam.users AS u
ANY LEFT JOIN elearning_exam.course_completions AS cc ON u.user_id = cc.user_id;

-- ALL version (more rows — one per completion):
SELECT u.user_id, u.username, cc.course_id
FROM elearning_exam.users AS u
ALL LEFT JOIN elearning_exam.course_completions AS cc ON u.user_id = cc.user_id;

-- 6.5
CREATE TABLE elearning_exam.user_consent_log
(
    user_id       UInt32,
    consent_type  String    TTL recorded_at + INTERVAL 1 YEAR,  -- column TTL
    recorded_at   DateTime
)
ENGINE = MergeTree()
ORDER BY (user_id, recorded_at)
TTL recorded_at + INTERVAL 2 YEAR DELETE;                       -- row TTL

-- Verify:
SELECT name, engine_full
FROM system.tables
WHERE database = 'elearning_exam' AND name = 'user_consent_log';
```

### 7. Access Control Solutions
```sql
-- 7.1
CREATE USER intern IDENTIFIED WITH sha256_password BY 'intern_pass'
    DEFAULT DATABASE elearning_exam;

CREATE ROLE intern_role;
GRANT SELECT ON elearning_exam.* TO intern_role;
GRANT intern_role TO intern;
SET DEFAULT ROLE intern_role TO intern;

-- 7.2
CREATE ROW POLICY cert_only
    ON elearning_exam.course_completions
    FOR SELECT
    USING certificate_issued = 1
    TO intern;

-- 7.3
CREATE QUOTA intern_quota
    FOR INTERVAL 1 HOUR
        MAX QUERIES 30,
        MAX READ ROWS 1000000
    TO intern;

CREATE SETTINGS PROFILE intern_profile
    SETTINGS
        readonly = 1,
        max_memory_usage = 500000000
    TO intern;
```

### 8. Replication and Sharding Solutions
```sql
-- 8.1
CREATE TABLE elearning_exam.course_completions ON CLUSTER 'elearning_cluster'
(
    event_id UUID,
    user_id UInt32,
    course_id LowCardinality(String),
    completed_at DateTime,
    score Decimal(5, 2),
    certificate_issued UInt8
)
ENGINE = ReplicatedMergeTree(
    '/clickhouse/tables/{shard}/elearning_exam/course_completions',
    '{replica}'
)
PRIMARY KEY (course_id, completed_at)
ORDER BY (course_id, completed_at, event_id);

-- 8.2
CREATE TABLE elearning_exam.course_completions_dist ON CLUSTER 'elearning_cluster'
AS elearning_exam.course_completions
ENGINE = Distributed(
    'elearning_cluster',
    'elearning_exam',
    'course_completions',
    cityHash64(user_id)
);

-- 8.3
-- 1. INSERT into Distributed buffers rows locally then ships them async to the
--    correct shard based on the sharding key. INSERT into ReplicatedMergeTree
--    writes directly to the local replica, which then replicates to peers.
-- 2. ON CLUSTER executes the DDL on all nodes of the named cluster simultaneously,
--    ensuring consistent schema without running statements on each node manually.
-- 3. One replica is down (active_replicas < total_replicas) and the healthy replica
--    has 500 pending replication tasks queued. Check system.replication_queue for
--    specific errors: SELECT * FROM system.replication_queue WHERE num_tries > 0;
```

### 9. System Tables and Settings Solutions
```sql
-- 9.1
SELECT
    table,
    count() AS part_count,
    sum(rows) AS total_rows,
    formatReadableSize(sum(bytes_on_disk)) AS total_size,
    round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 2) AS compression_ratio
FROM system.parts
WHERE database = 'elearning_exam' AND active = 1
GROUP BY table
ORDER BY sum(bytes_on_disk) DESC;

-- 9.2
SELECT count(), avg(score)
FROM elearning_exam.course_completions
SETTINGS max_threads = 2, max_memory_usage = 100000000, max_execution_time = 5;

-- Find and kill a long-running query:
SELECT query_id, user, elapsed, left(query, 80) AS preview
FROM system.processes
WHERE elapsed > 30
ORDER BY elapsed DESC;

KILL QUERY WHERE query_id = '<query_id_from_above>';
```
</details>
