#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

CT="${CT:-foodies-db}"
DBUSER="${DBUSER:-foodies}"
DBNAME="${DBNAME:-foodies}"

mkdir -p bench
OUT="bench/$(date +%Y-%m-%d)-indices-fefo.txt"

echo "== expediente de índices =="
docker exec -i "$CT" psql -U "$DBUSER" -d "$DBNAME" -v ON_ERROR_STOP=1 \
  < tests/benchmark.sql > "$OUT" 2>&1

echo "--- resumen ---"
grep -E "Index Scan|Seq Scan|Execution Time|Shared Hit Blocks|Shared Read Blocks" "$OUT" | head -20
echo ""
echo "Expediente guardado en $OUT"
