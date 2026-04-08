-- ============================================================
-- EXERCISE 9: REPLICATION AND SHARDING
-- ClickHouse Certified Developer Exam Practice
-- ============================================================
-- Topics covered:
--   ✓ ReplicatedMergeTree engine syntax and ZooKeeper paths
--   ✓ Converting MergeTree → ReplicatedMergeTree
--   ✓ Distributed engine
--   ✓ remote() / remoteSecure() table functions
--   ✓ system.clusters, system.replicas, system.replication_queue
--   ✓ ON CLUSTER clause
-- ============================================================
--
-- NOTE: This ClickPi environment is a single-node Docker setup
-- without ZooKeeper/Keeper, so ReplicatedMergeTree tables and
-- Distributed tables cannot be created and run here.
--
-- This exercise focuses on SYNTAX KNOWLEDGE and CONCEPTUAL
-- UNDERSTANDING tested on the exam. Each section shows the
-- correct DDL with detailed comments, plus system table queries
-- that DO work on single-node to explore cluster metadata.
-- ============================================================

-- PREREQUISITE: Run exercises 01 and 02 first.

-- ─────────────────────────────────────────────
-- 9.1  ReplicatedMergeTree syntax
-- ─────────────────────────────────────────────

-- ReplicatedMergeTree is the replicated version of MergeTree.
-- It stores data on multiple nodes and keeps them in sync via
-- ZooKeeper (or ClickHouse Keeper).

-- SYNTAX (do not run — requires ZooKeeper):
--
-- CREATE TABLE db.table_name
-- (
--     column1 Type1,
--     column2 Type2
-- )
-- ENGINE = ReplicatedMergeTree('/clickhouse/tables/{shard}/table_name', '{replica}')
-- PARTITION BY ...
-- ORDER BY ...;

-- PATH PARAMETERS:
-- Arg 1: ZooKeeper path — uniquely identifies the table across the cluster.
--   Convention: /clickhouse/tables/{shard}/table_name
--   • {shard} is a macro substituted from the server config (e.g., '01')
--   • All replicas of the same shard share the SAME ZooKeeper path
--
-- Arg 2: Replica name — uniquely identifies THIS replica within the shard.
--   Convention: {replica} macro from config (e.g., 'replica_1')
--   • Each replica in the same shard MUST have a different replica name

-- TIP: The macros {shard} and {replica} are defined in the server config:
--   <macros>
--       <shard>01</shard>
--       <replica>replica_1</replica>
--   </macros>
-- The exam may ask you to fill in the ZooKeeper path or identify
-- which argument is the path vs. replica name.

-- All Replicated variants follow the same pattern:
-- ReplicatedMergeTree, ReplicatedReplacingMergeTree,
-- ReplicatedAggregatingMergeTree, ReplicatedCollapsingMergeTree,
-- ReplicatedVersionedCollapsingMergeTree, ReplicatedSummingMergeTree

-- EXAMPLE: ReplicatedReplacingMergeTree (syntax only)
--
-- CREATE TABLE db.user_profiles
-- (
--     user_id UInt32,
--     name String,
--     updated_at DateTime
-- )
-- ENGINE = ReplicatedReplacingMergeTree(
--     '/clickhouse/tables/{shard}/user_profiles',
--     '{replica}',
--     updated_at   -- version column, same as non-replicated variant
-- )
-- ORDER BY user_id;


-- ─────────────────────────────────────────────
-- 9.2  Converting MergeTree → ReplicatedMergeTree
-- ─────────────────────────────────────────────

-- In ClickHouse 22.7+, you can convert an existing MergeTree table
-- to ReplicatedMergeTree without recreating it:
--
-- ALTER TABLE db.table_name
--     MODIFY ENGINE = ReplicatedMergeTree(
--         '/clickhouse/tables/{shard}/table_name',
--         '{replica}'
--     );
--
-- This preserves existing data and partitions.

-- To convert BACK (remove replication):
--
-- ALTER TABLE db.table_name MODIFY ENGINE = MergeTree();

-- TIP: The exam may present a scenario where you need to enable
-- replication on an existing table. Know that ALTER TABLE MODIFY ENGINE
-- is the correct approach — you do NOT need to DROP and recreate.


-- ─────────────────────────────────────────────
-- 9.3  Distributed engine
-- ─────────────────────────────────────────────

-- The Distributed engine is a "virtual" table that routes queries
-- to underlying local tables across cluster nodes. It does not
-- store data itself.

-- SYNTAX (do not run — requires a cluster):
--
-- CREATE TABLE db.table_dist
-- (
--     column1 Type1,
--     column2 Type2
-- )
-- ENGINE = Distributed(
--     'cluster_name',       -- name of the cluster (from config)
--     'database_name',      -- database containing the local table
--     'local_table_name',   -- the actual MergeTree/Replicated table
--     sharding_key          -- expression for distributing inserts (e.g., rand())
-- );

-- EXAMPLE: Distributed table over a replicated local table
--
-- CREATE TABLE analytics.events_dist AS analytics.events_local
-- ENGINE = Distributed('my_cluster', 'analytics', 'events_local', cityHash64(user_id));

-- HOW IT WORKS:
-- SELECT: the Distributed table sends the query to ALL shards, collects
--         partial results, and merges them on the initiator node.
-- INSERT: the sharding_key expression determines which shard receives
--         each row. Common keys: rand(), cityHash64(user_id), intHash32(id).

-- TIP: INSERT INTO Distributed is "fire and forget" — rows are buffered
-- locally then shipped async. For guaranteed delivery, insert directly
-- into the local ReplicatedMergeTree tables.

-- TIP: Distributed tables should mirror the schema of the local table.
-- Using `AS local_table` copies the column definitions automatically.


-- ─────────────────────────────────────────────
-- 9.4  remote() and remoteSecure() table functions
-- ─────────────────────────────────────────────

-- remote() lets you query another ClickHouse server ad-hoc,
-- without creating a Distributed table.

-- SYNTAX:
-- SELECT * FROM remote('host:port', 'database', 'table', 'user', 'password');

-- EXAMPLES (syntax only — won't connect on single node):
--
-- Query a remote server:
-- SELECT count() FROM remote('192.168.1.100:9000', 'analytics', 'events', 'default', '');
--
-- Query multiple servers (comma-separated):
-- SELECT count() FROM remote('node1:9000,node2:9000,node3:9000', 'analytics', 'events');
--
-- Use remoteSecure() for TLS connections (port 9440 by default):
-- SELECT count() FROM remoteSecure('secure-node:9440', 'db', 'table', 'user', 'pass');

-- You CAN use remote() on this single-node setup to query itself:
SELECT count()
FROM remote('localhost:9000', 'exam_practice', 'sales_orders', 'developer', 'clickpass');

-- TIP: remote() is useful for one-off cross-cluster queries and migrations.
-- For recurring queries, create a Distributed table instead.


-- ─────────────────────────────────────────────
-- 9.5  System tables for cluster metadata
-- ─────────────────────────────────────────────

-- These system tables work even on a single-node installation.

-- system.clusters: lists all configured clusters
SELECT
    cluster,
    shard_num,
    replica_num,
    host_name,
    port,
    is_local
FROM system.clusters;

-- TIP: Even single-node ClickHouse has default clusters.
-- In a multi-node setup, this table shows all shards and replicas.

-- system.macros: shows the server's macro values ({shard}, {replica})
SELECT * FROM system.macros;

-- system.replicas: shows replication status for ReplicatedMergeTree tables
-- (will be empty on this single-node setup without ZooKeeper)
SELECT
    database,
    table,
    is_leader,
    total_replicas,
    active_replicas,
    queue_size,
    inserts_in_queue,
    merges_in_queue,
    log_pointer,
    last_queue_update
FROM system.replicas;

-- system.replication_queue: shows pending replication tasks
-- (empty without replicated tables)
SELECT
    database,
    table,
    type,
    create_time,
    num_tries,
    last_exception
FROM system.replication_queue;

-- TIP: On the exam, you may be asked to diagnose replication lag.
-- Key indicators:
--   • queue_size > 0 in system.replicas → tasks pending
--   • active_replicas < total_replicas → a replica is down
--   • last_exception in system.replication_queue → specific error


-- ─────────────────────────────────────────────
-- 9.6  ON CLUSTER clause
-- ─────────────────────────────────────────────

-- ON CLUSTER runs a DDL statement on ALL nodes of a cluster
-- simultaneously. This ensures schema consistency.

-- SYNTAX (do not run — requires a real cluster):
--
-- CREATE TABLE db.events ON CLUSTER 'my_cluster'
-- (
--     event_id UInt64,
--     event_time DateTime,
--     user_id UInt32
-- )
-- ENGINE = ReplicatedMergeTree('/clickhouse/tables/{shard}/events', '{replica}')
-- ORDER BY (event_time, event_id);

-- ON CLUSTER works with most DDL:
--   CREATE TABLE ... ON CLUSTER 'cluster_name'
--   DROP TABLE ... ON CLUSTER 'cluster_name'
--   ALTER TABLE ... ON CLUSTER 'cluster_name'
--   CREATE DATABASE ... ON CLUSTER 'cluster_name'
--   CREATE DICTIONARY ... ON CLUSTER 'cluster_name'

-- TIP: Without ON CLUSTER, you would need to run the DDL on each node
-- individually. ON CLUSTER is the standard way to manage schemas in
-- a clustered environment.

-- TIP: The typical pattern for a sharded + replicated setup:
-- 1. CREATE TABLE local_table ON CLUSTER ... ENGINE = ReplicatedMergeTree(...)
-- 2. CREATE TABLE dist_table ON CLUSTER ... ENGINE = Distributed(...)
-- Queries go through the Distributed table; data lives in the local table.


-- ─────────────────────────────────────────────
-- 9.7  PRACTICE CHALLENGES
-- ─────────────────────────────────────────────

-- CHALLENGE 9.A (syntax exercise — write the DDL, don't run it):
-- You have a cluster named 'production' with 3 shards and 2 replicas each.
-- Write the CREATE TABLE statement for a ReplicatedAggregatingMergeTree
-- table called `analytics.daily_metrics` with columns:
--   metric_date Date, metric_name LowCardinality(String),
--   value_sum AggregateFunction(sum, Float64),
--   value_count AggregateFunction(count, UInt64)
-- Use the standard ZooKeeper path convention and macros.
-- Include ON CLUSTER.

-- CHALLENGE 9.B (syntax exercise):
-- Write the CREATE TABLE statement for a Distributed table called
-- `analytics.daily_metrics_dist` that sits on top of the local table
-- from Challenge 9.A. Use cityHash64(metric_name) as the sharding key.

-- CHALLENGE 9.C:
-- Write a query using remote() to count rows in a table called
-- 'logs.access_log' on three servers: log1:9000, log2:9000, log3:9000.
-- Use user 'reader' with password 'read_pass'.

-- CHALLENGE 9.D (conceptual):
-- A replica shows queue_size = 1500 and active_replicas = 1 out of
-- total_replicas = 2 in system.replicas. What does this indicate?
-- What system table would you check for the specific error?
-- Write the diagnostic query.
