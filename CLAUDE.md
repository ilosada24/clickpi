# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

ClickPi is a Docker-based study lab for the **ClickHouse Certified Developer** exam. It spins up ClickHouse + MinIO (S3-compatible storage) with pre-loaded sample data and SQL exercise files covering every exam topic.

## Common Commands

```bash
# Start the environment
./start.sh

# Stop (prompts whether to remove volumes)
./stop.sh

# Full teardown including volumes
docker compose down -v

# Interactive ClickHouse CLI
docker exec -it clickhouse-server clickhouse-client -u developer --password clickpass

# Run a full exercise file
docker exec -i clickhouse-server clickhouse-client \
  -u developer --password clickpass --multiquery \
  < exercises/01_modeling_data.sql

# HTTP query (one-liner)
curl -u developer:clickpass 'http://localhost:8123/?query=SELECT+version()'
```

## Architecture

Two services on the `clickpi-net` Docker bridge network:

- **ClickHouse** (`clickhouse-server`) — HTTP on `:8123`, native TCP on `:9000`
- **MinIO** — API on `:9001`, web console on `:9002` (credentials: `minioadmin` / `minioadmin123`)

A one-shot `minio-setup` container runs at startup to create two buckets and upload sample data files:
- `clickhouse-imports` — holds `sales_data.csv` and `events.tsv` for import exercises
- `clickhouse-data` — used as the S3 disk backend for MergeTree tables

The `./data/` directory is mounted into the container at `/var/lib/clickhouse/user_files`, making it accessible via the `file()` table function. The `./exercises/` directory is mounted at `/exercises/`.

## ClickHouse Configuration

- **S3 disk**: `s3_minio` storage disk and `s3_policy` storage policy are pre-configured in `config/clickhouse/config.d/s3_storage.xml`. Any MergeTree table can use `SETTINGS storage_policy = 's3_policy'` to store data in MinIO.
- **Developer user**: defined in `config/clickhouse/users.d/developer.xml` with experimental features enabled: lightweight deletes (`allow_experimental_lightweight_delete`) and projection optimization.
- Inside queries, reference MinIO as `http://minio:9000/...` (the internal Docker hostname), not `localhost`.

## Exercise Structure

Files are designed to run in order (each builds on the previous):

| File | Topic |
|------|-------|
| `00_data_needed.sql` | Loading large public datasets from S3 (NYC Taxi, GitHub) |
| `01_modeling_data.sql` | Databases, tables, data types, primary keys, dictionaries |
| `02_inserting_data.sql` | CSV/TSV/Parquet, S3/MinIO imports, transformations |
| `03_analyzing_data.sql` | String/date functions, aggregates, GROUP BY, window functions, array functions |
| `04_optimizing_performance.sql` | Materialized views, AggregatingMergeTree, projections, skipping indexes, PREWHERE, EXPLAIN, partition management |
| `05_deduplication_mutations.sql` | Lightweight DELETE, ReplacingMergeTree, CollapsingMergeTree, Versioned, TTL |
| `06_mock_exam.md` | Comprehensive mock exam covering all topics, with solutions |
| `07_joins_and_ctes.sql` | INNER/LEFT/RIGHT/FULL JOIN, ANY vs ALL semantics, CTEs, subqueries, UNION ALL |
| `08_access_control.sql` | Users, roles, grants, row policies, quotas, settings profiles |
| `09_replication_and_sharding.sql` | ReplicatedMergeTree, Distributed engine, clusters, remote() |
| `10_system_tables_and_settings.sql` | system.parts/columns/merges/disks, key settings, KILL QUERY |
| `11_external_engines.sql` | URL, MySQL, PostgreSQL engines, Memory, Null, Buffer, Set, Join, merge() |
