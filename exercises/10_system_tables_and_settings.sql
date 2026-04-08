-- ============================================================
-- EXERCISE 10: SYSTEM TABLES AND SETTINGS
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ system.parts deep dive
--   ✓ system.columns
--   ✓ system.merges and system.mutations
--   ✓ system.disks and system.storage_policies
--   ✓ system.processes and KILL QUERY
--   ✓ Key server settings
--   ✓ system.settings exploration
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 10.1  system.parts — the most important system table
-- ─────────────────────────────────────────────

-- Every MergeTree table stores data in immutable "parts". Understanding
-- parts is critical for performance tuning and the exam.

-- Overview of parts for sales_orders
SELECT
    name,
    partition,
    partition_id,
    rows,
    bytes_on_disk,
    formatReadableSize(bytes_on_disk) AS size,
    data_compressed_bytes,
    data_uncompressed_bytes,
    round(data_uncompressed_bytes / data_compressed_bytes, 2) AS compression_ratio,
    modification_time,
    active
FROM system.parts
WHERE database = 'exam_practice'
  AND table = 'sales_orders'
  AND active = 1
ORDER BY modification_time DESC;

-- TIP: active = 1 means the part is currently used in queries.
-- active = 0 means it has been merged into a larger part but not yet
-- cleaned up. Always filter on active = 1 for accurate counts.

-- Aggregate part statistics per table
SELECT
    database,
    table,
    count() AS part_count,
    sum(rows) AS total_rows,
    formatReadableSize(sum(bytes_on_disk)) AS total_size,
    min(modification_time) AS oldest_part,
    max(modification_time) AS newest_part
FROM system.parts
WHERE database = 'exam_practice' AND active = 1
GROUP BY database, table
ORDER BY total_rows DESC;

-- Check the min/max values stored in each part (useful for understanding
-- how ClickHouse prunes parts during queries)
SELECT
    name,
    rows,
    min_date,
    max_date,
    min_block_number,
    max_block_number,
    level         -- merge level: 0 = freshly inserted, higher = merged
FROM system.parts
WHERE database = 'exam_practice'
  AND table = 'sales_orders'
  AND active = 1
ORDER BY min_block_number;

-- TIP: The exam may ask about the part naming convention:
-- partition_id + min_block + max_block + level
-- e.g., "all_1_3_1" means: all partition, blocks 1-3, merge level 1


-- ─────────────────────────────────────────────
-- 10.2  system.columns
-- ─────────────────────────────────────────────

-- Explore column metadata: types, compression, defaults
SELECT
    name,
    type,
    default_kind,
    default_expression,
    compression_codec,
    comment
FROM system.columns
WHERE database = 'exam_practice'
  AND table = 'sales_orders'
ORDER BY position;

-- Check total data size per column (identifies bloated columns)
SELECT
    name,
    type,
    formatReadableSize(data_compressed_bytes) AS compressed,
    formatReadableSize(data_uncompressed_bytes) AS uncompressed,
    round(data_uncompressed_bytes / data_compressed_bytes, 2) AS ratio
FROM system.columns
WHERE database = 'exam_practice'
  AND table = 'sales_orders'
ORDER BY data_compressed_bytes DESC;

-- TIP: If a String column compresses poorly (ratio near 1.0), consider
-- LowCardinality(String) for columns with few unique values. The exam
-- tests this optimization frequently.

-- Find all Nullable columns (they add overhead — extra null bitmap)
SELECT database, table, name, type
FROM system.columns
WHERE database = 'exam_practice'
  AND type LIKE 'Nullable%'
ORDER BY database, table, name;


-- ─────────────────────────────────────────────
-- 10.3  system.merges and system.mutations
-- ─────────────────────────────────────────────

-- system.merges: shows currently running background merge operations
SELECT
    database,
    table,
    elapsed,
    progress,
    num_parts,
    rows_read,
    rows_written,
    formatReadableSize(bytes_read_uncompressed) AS read_size,
    is_mutation
FROM system.merges
WHERE database = 'exam_practice';
-- (Likely empty — merges are fast on small tables)

-- TIP: is_mutation = 1 means this merge is executing a mutation
-- (ALTER TABLE UPDATE/DELETE). Mutations rewrite parts.

-- system.mutations: shows all mutations (completed and in-progress)
SELECT
    database,
    table,
    mutation_id,
    command,
    create_time,
    is_done,
    latest_fail_reason,
    parts_to_do
FROM system.mutations
WHERE database = 'exam_practice'
ORDER BY create_time DESC
LIMIT 10;

-- TIP: If parts_to_do > 0 and is_done = 0, the mutation is still running.
-- If latest_fail_reason is not empty, the mutation has failed and needs
-- investigation. Failed mutations block subsequent mutations.

-- Kill a stuck mutation (syntax):
-- KILL MUTATION WHERE database = 'exam_practice' AND table = 'sales_orders' AND mutation_id = 'mutation_0000000001';


-- ─────────────────────────────────────────────
-- 10.4  system.disks and system.storage_policies
-- ─────────────────────────────────────────────

-- system.disks: shows all configured storage disks
SELECT
    name,
    path,
    type,
    formatReadableSize(free_space) AS free,
    formatReadableSize(total_space) AS total,
    formatReadableSize(keep_free_space) AS reserved
FROM system.disks;

-- TIP: The 'default' disk is local storage. The 's3_minio' disk
-- (configured in this lab) stores data in MinIO object storage.

-- system.storage_policies: shows how disks are organized into policies
SELECT
    policy_name,
    volume_name,
    volume_priority,
    disks,
    max_data_part_size,
    move_factor
FROM system.storage_policies;

-- Check which storage policy a table uses
SELECT
    name,
    engine,
    storage_policy,
    total_rows,
    formatReadableSize(total_bytes) AS size
FROM system.tables
WHERE database = 'exam_practice'
  AND engine LIKE '%MergeTree%'
ORDER BY total_rows DESC;

-- Check which disk each part is on (useful for TTL MOVE verification)
SELECT
    table,
    name AS part_name,
    disk_name,
    rows,
    formatReadableSize(bytes_on_disk) AS size
FROM system.parts
WHERE database = 'exam_practice'
  AND active = 1
  AND disk_name != 'default'
ORDER BY table, name;


-- ─────────────────────────────────────────────
-- 10.5  system.processes and KILL QUERY
-- ─────────────────────────────────────────────

-- system.processes: shows currently running queries
SELECT
    query_id,
    user,
    elapsed,
    read_rows,
    formatReadableSize(read_bytes) AS read_size,
    formatReadableSize(memory_usage) AS memory,
    left(query, 80) AS query_preview
FROM system.processes
WHERE is_initial_query = 1
ORDER BY elapsed DESC;

-- TIP: is_initial_query = 1 filters to user-initiated queries only
-- (excludes internal sub-queries spawned by the system).

-- KILL QUERY terminates a running query by its query_id:
-- KILL QUERY WHERE query_id = 'some-query-id-here';

-- You can also kill by user or by pattern:
-- KILL QUERY WHERE user = 'analyst';
-- KILL QUERY WHERE query LIKE '%heavy_table%';

-- KILL QUERY options:
-- KILL QUERY WHERE ... SYNC;   -- wait for termination (default is ASYNC)

-- TIP: The exam may ask how to stop a long-running query.
-- Answer: KILL QUERY WHERE query_id = '...'
-- You find the query_id from system.processes.


-- ─────────────────────────────────────────────
-- 10.6  Key server settings
-- ─────────────────────────────────────────────

-- These settings frequently appear on the exam. Know what each does,
-- its default, and when to change it.

-- max_threads: number of threads for query execution
-- Default: number of CPU cores. Lower for resource isolation.
SELECT name, value, changed, description
FROM system.settings WHERE name = 'max_threads';

-- Set per-query:
-- SELECT count() FROM big_table SETTINGS max_threads = 2;

-- max_memory_usage: memory limit per query (bytes)
-- Default: 0 (unlimited, bounded by max_server_memory_usage)
SELECT name, value, changed, description
FROM system.settings WHERE name = 'max_memory_usage';

-- max_execution_time: query timeout in seconds (0 = no limit)
SELECT name, value, changed, description
FROM system.settings WHERE name = 'max_execution_time';

-- max_rows_to_read: abort query if it would scan more than N rows
-- Useful as a safety net against accidental full-table scans.
SELECT name, value, changed, description
FROM system.settings WHERE name = 'max_rows_to_read';

-- join_algorithm: controls how JOINs are executed
-- 'hash' (default), 'partial_merge' (for large right tables),
-- 'auto' (ClickHouse chooses), 'direct' (for Dictionary/Join engine)
SELECT name, value, changed, description
FROM system.settings WHERE name = 'join_algorithm';

-- max_block_size: rows processed per block (default 65536)
-- Affects memory usage and pipeline granularity.
SELECT name, value, changed, description
FROM system.settings WHERE name = 'max_block_size';

-- input_format_allow_errors_ratio: fraction of errors tolerated during import
-- Default: 0 (zero tolerance). Set to 0.1 to allow up to 10% bad rows.
SELECT name, value, changed, description
FROM system.settings WHERE name = 'input_format_allow_errors_ratio';

-- input_format_allow_errors_num: absolute number of errors tolerated
SELECT name, value, changed, description
FROM system.settings WHERE name = 'input_format_allow_errors_num';

-- TIP: You can override settings per query using the SETTINGS clause:
-- SELECT ... FROM ... SETTINGS max_threads = 2, max_memory_usage = 1000000000;
-- Or per session: SET max_threads = 2;
-- Or via user profiles (see exercise 08).

-- Demonstrate setting per-query overrides
SELECT count()
FROM exam_practice.sales_orders
SETTINGS max_threads = 1, max_execution_time = 10;


-- ─────────────────────────────────────────────
-- 10.7  Exploring system.settings
-- ─────────────────────────────────────────────

-- system.settings shows ALL settings with their current/default values
SELECT
    name,
    value,
    changed,         -- 1 if modified from default
    description,
    min,             -- minimum allowed value (if set by profile)
    max,             -- maximum allowed value (if set by profile)
    readonly,        -- 0 = writable, 1 = read-only, 2 = changeable within bounds
    type
FROM system.settings
WHERE name LIKE '%memory%'
ORDER BY name
LIMIT 20;

-- Find all settings that have been changed from their defaults
SELECT name, value, description
FROM system.settings
WHERE changed = 1
ORDER BY name;

-- Search for settings related to a topic
SELECT name, value, description
FROM system.settings
WHERE name LIKE '%merge%' OR description LIKE '%merge%'
ORDER BY name
LIMIT 20;

-- TIP: The readonly column is important for the exam:
--   0 = the user can SET this freely
--   1 = the user cannot change this (locked by admin/profile)
--   2 = the user can change it within min/max bounds set by a profile


-- ─────────────────────────────────────────────
-- 10.8  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 10.A:
-- Write a query that finds the 3 tables with the most parts in
-- the exam_practice database. Show table name, part count, total rows,
-- and total size on disk. Only count active parts.

-- CHALLENGE 10.B:
-- Write a query to find all columns across all exam_practice tables
-- that have a compression ratio worse than 2:1 (uncompressed/compressed < 2).
-- These are candidates for codec optimization.

-- CHALLENGE 10.C:
-- Run a SELECT with max_execution_time = 1 against a table.
-- Then check system.query_log for the query — was it cancelled?
-- What exception type appears?

-- CHALLENGE 10.D:
-- Write a diagnostic query that would help you understand why a
-- mutation is stuck: show the mutation command, when it was created,
-- how many parts remain, and any failure reason.
-- Hint: JOIN system.mutations with system.parts to cross-reference.
