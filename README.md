# ClickPi – ClickHouse Certified Developer Exam Lab

A self-contained Docker environment for studying and practicing for the
**ClickHouse Certified Developer** exam. Includes ClickHouse, MinIO (S3-compatible
storage), a CLI client container, sample datasets, and exercises covering every
exam topic.

---

## Architecture

```
┌──────────────────────────────────────────────────────────┐
│                   Docker Network (clickpi-net)            │
│                                                          │
│  ┌──────────────┐  ┌──────────────┐                     │
│  │  ClickHouse   │  │    MinIO      │                     │
│  │  Server       │  │  (S3-compat) │                     │
│  │              │  │              │                     │
│  │  :8123 HTTP   │  │  :9001 API   │                     │
│  │  :9000 Native │  │  :9002 UI    │                     │
│  └──────────────┘  └──────────────┘                     │
│         ▲                ▲                               │
│         │                │                               │
│         └────────────────┘                               │
└──────────────────────────────────────────────────────────┘
```

## Quick Start

```bash
# 1. Start everything
chmod +x start.sh stop.sh
./start.sh

# 2. Connect to ClickHouse interactively
docker exec -it clickhouse-server clickhouse-client -u developer --password clickpass

# 3. Run full exercise files
docker exec -i clickhouse-server clickhouse-client \
  -u developer --password clickpass --multiquery \
  < exercises/01_modeling_data.sql
```

## Access Points

| Service              | URL / Command                                       | Credentials                    |
|----------------------|-----------------------------------------------------|--------------------------------|
| **ClickHouse CLI**   | `docker exec -it clickhouse-server clickhouse-client`| `developer` / `clickpass`      |
| **ClickHouse HTTP**  | http://localhost:8123                                | `developer` / `clickpass`      |
| **MinIO Console**    | http://localhost:9002                                | `minioadmin` / `minioadmin123` |
| **MinIO API**        | http://localhost:9001                                | `minioadmin` / `minioadmin123` |

## Exercises

The exercises are designed to be run **in order**, and each builds on the previous:

| # | File | Exam Topic | What You'll Practice |
| 0 | `00_data_needed.sql` | **Real World Data** | Instructions and queries to stream huge public datasets directly using S3 (NYC taxi, GitHub, etc.) |
| 1 | `01_modeling_data.sql` | **Modeling Data** | Databases, tables, data types, primary keys, dictionaries |
| 2 | `02_inserting_data.sql` | **Inserting Data** | CSV/TSV/Parquet files, S3/MinIO imports, transformations, table-to-table |
| 3 | `03_analyzing_data.sql` | **Analyzing Data** | String/date functions, aggregates, GROUP BY, quantiles, funnels, window functions, array functions |
| 4 | `04_optimizing_performance.sql` | **Optimizing Performance** | Materialized views, AggregatingMergeTree, SummingMergeTree, projections, skipping indexes, PREWHERE, EXPLAIN, partition management |
| 5 | `05_deduplication_mutations.sql` | **Deduplication & Mutations** | Lightweight DELETE, ReplacingMergeTree, CollapsingMergeTree, VersionedCollapsingMergeTree, TTL (column, row, MOVE to S3) |
| 6 | `06_mock_exam.md` | **Mock Exam** | A comprehensive practical mock exam covering all certification topics, with solutions |
| 7 | `07_joins_and_ctes.sql` | **Joins, CTEs & Subqueries** | INNER/LEFT/RIGHT/FULL JOIN, ANY vs ALL semantics, CROSS JOIN, CTEs, subqueries, UNION ALL, JOIN performance tips |

### How to run exercises

**Option A – Interactively (recommended for learning):**
```bash
# Connect to the CLI from your host terminal
docker exec -it clickhouse-server clickhouse-client -u developer --password clickpass

# Then copy/paste SQL statements one at a time
```

**Option B – Run a full exercise file:**
```bash
docker exec -i clickhouse-server clickhouse-client \
  -u developer --password clickpass --multiquery \
  < exercises/01_modeling_data.sql
```

## Sample Data

| File | Format | Description | Rows |
|------|--------|-------------|------|
| `data/sales_data.csv` | CSV | E-commerce orders with products, prices, countries | 50 |
| `data/events.tsv` | TSV | Web analytics events (views, clicks, purchases) | 40 |

Both files are pre-uploaded to MinIO bucket `clickhouse-imports` on startup.

## MinIO / S3 Integration

The environment is pre-configured with:
- **S3 disk**: `s3_minio` available as a storage policy for MergeTree tables
- **S3 table function**: Use `s3('http://minio:9000/bucket/file', ...)` in queries
- **Buckets**: `clickhouse-data` (for S3 disk storage) and `clickhouse-imports` (for data files)

### Example: Create a table on S3 storage
```sql
CREATE TABLE my_s3_table (id UInt64, value String)
ENGINE = MergeTree()
ORDER BY id
SETTINGS storage_policy = 's3_policy';
```

### Example: Read from MinIO
```sql
SELECT * FROM s3(
    'http://minio:9000/clickhouse-imports/sales_data.csv',
    'minioadmin', 'minioadmin123',
    'CSVWithNames'
) LIMIT 5;
```

## Exam Tips

1. **Practice with the CLI** – The real exam uses a terminal-based interface
2. **Use the docs** – You can access [clickhouse.com/docs](https://clickhouse.com/docs) during the exam
3. **Focus on efficiency** – Choose `LowCardinality`, appropriate numeric types, and good primary keys
4. **Understand merge semantics** – Know when data deduplication happens (at merge time) vs. query time (`FINAL`)
5. **Master `*State` / `*Merge`** – For AggregatingMergeTree materialized views
6. **Window functions for top-N** – `ROW_NUMBER() OVER (PARTITION BY ... ORDER BY ...)` in a subquery, then filter on `rn <= N`, is a classic exam pattern
7. **Use PREWHERE for large scans** – Place the most selective filter in `PREWHERE`; verify index usage with `EXPLAIN INDEXES = 1`
8. **Time management** – ~10 tasks in 2 hours, budget ~12 minutes per task

## Cleanup

```bash
# Stop containers (preserves data)
./stop.sh

# Full cleanup with volume removal
docker compose down -v
```

## Project Structure

```
clickpi/
├── docker-compose.yml          # Main orchestration
├── start.sh                    # Quick-start script
├── stop.sh                     # Teardown script
├── README.md
├── config/
│   └── clickhouse/
│       ├── config.d/
│       │   ├── s3_storage.xml  # MinIO S3 disk config
│       │   └── logging.xml     # Logging config
│       └── users.d/
│           ├── developer.xml   # Developer user profile
│           └── default-user.xml # Removes built-in default user
├── data/
│   ├── sales_data.csv          # Sample sales data
│   └── events.tsv              # Sample web events data
└── exercises/
    ├── 00_data_needed.sql
    ├── 01_modeling_data.sql
    ├── 02_inserting_data.sql
    ├── 03_analyzing_data.sql
    ├── 04_optimizing_performance.sql
    ├── 05_deduplication_mutations.sql
    ├── 06_mock_exam.md
    └── 07_joins_and_ctes.sql
```
