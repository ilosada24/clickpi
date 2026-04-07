#!/bin/bash
# ============================================================
# Quick Start Script for ClickPi Study Environment
# ============================================================
set -e

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}"
echo "╔══════════════════════════════════════════════════════════╗"
echo "║           ClickPi – ClickHouse Exam Lab                 ║"
echo "║      ClickHouse Certified Developer Study Env           ║"
echo "╚══════════════════════════════════════════════════════════╝"
echo -e "${NC}"

# Step 1: Start containers
echo -e "${YELLOW}▶ Starting Docker containers...${NC}"
docker compose up -d

# Step 2: Wait for ClickHouse to be healthy
echo -e "${YELLOW}▶ Waiting for ClickHouse to be ready...${NC}"
MAX_WAIT=60
WAITED=0
until docker exec clickhouse-server clickhouse-client \
    -u developer --password clickpass --query "SELECT 1" &>/dev/null; do
    if [ "$WAITED" -ge "$MAX_WAIT" ]; then
        echo -e "\033[0;31mERROR: ClickHouse did not become ready within ${MAX_WAIT}s.\033[0m" >&2
        exit 1
    fi
    sleep 1
    WAITED=$((WAITED + 1))
done
echo -e "${GREEN}✓ ClickHouse is ready!${NC}"

echo ""
echo -e "${GREEN}═══════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Environment is ready! Here's how to use it:${NC}"
echo -e "${GREEN}═══════════════════════════════════════════════════════════${NC}"
echo ""

echo -e "  ${BLUE}Connect directly to server:${NC}"
echo "    docker exec -it clickhouse-server clickhouse-client -u developer --password clickpass"
echo ""
echo -e "  ${BLUE}Run an exercise file:${NC}"
echo "    docker exec -i clickhouse-server clickhouse-client -u developer --password clickpass --multiquery < exercises/01_modeling_data.sql"
echo ""
echo -e "  ${BLUE}MinIO Console:${NC}"
echo "    http://localhost:9002  (user: minioadmin / pass: minioadmin123)"
echo ""
echo -e "  ${BLUE}ClickHouse HTTP interface:${NC}"
echo "    http://localhost:8123"
echo ""
echo -e "  ${BLUE}Exercises (run in order):${NC}"
echo "    /exercises/01_modeling_data.sql"
echo "    /exercises/02_inserting_data.sql"
echo "    /exercises/03_analyzing_data.sql"
echo "    /exercises/04_optimizing_performance.sql"
echo "    /exercises/05_deduplication_mutations.sql"
echo "    /exercises/07_joins_and_ctes.sql"
echo ""
