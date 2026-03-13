#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-6391}"
KEYS="${2:-65536}"
VALUE_BYTES="${3:-1024}"
REQUESTS="${4:-80000}"
OUT_DIR="${5:-$(pwd)/phase2_redis_direct/results}"
TIMEOUT_SEC="${TIMEOUT_SEC:-120}"
BENCH_CLIENTS="${BENCH_CLIENTS:-4}"
BENCH_PIPELINE="${BENCH_PIPELINE:-1}"

REDIS_BIN="${REDIS_BIN:-/usr/bin/redis-server}"
CLI_BIN="${CLI_BIN:-/usr/bin/redis-cli}"
BENCH_BIN="${BENCH_BIN:-/usr/bin/redis-benchmark}"

mkdir -p "$OUT_DIR"

if [[ ! -x "$REDIS_BIN" ]]; then
    echo "ERROR: redis-server not found: $REDIS_BIN"
    exit 1
fi
if [[ ! -x "$CLI_BIN" ]]; then
    echo "ERROR: redis-cli not found: $CLI_BIN"
    exit 1
fi
if [[ ! -x "$BENCH_BIN" ]]; then
    echo "ERROR: redis-benchmark not found: $BENCH_BIN"
    exit 1
fi

LOG_FILE="$OUT_DIR/baseline_redis.log"
SET_CSV="$OUT_DIR/baseline_set.csv"
GET_CSV="$OUT_DIR/baseline_get.csv"
SUMMARY_FILE="$OUT_DIR/baseline_summary.txt"

parse_rps() {
    local op="$1"
    local file="$2"
    awk -F',' -v target="$op" '$1 ~ ("\"" target "\"") {gsub(/"/, "", $2); print $2}' "$file" | tail -n1
}

"$REDIS_BIN" --port "$PORT" --save "" --appendonly no --loglevel warning --logfile "" > "$LOG_FILE" 2>&1 &
REDIS_PID=$!

cleanup() {
    if kill -0 "$REDIS_PID" >/dev/null 2>&1; then
        "$CLI_BIN" -p "$PORT" shutdown nosave >/dev/null 2>&1 || true
        sleep 1
        kill "$REDIS_PID" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

for _ in $(seq 1 40); do
    if "$CLI_BIN" -p "$PORT" ping >/dev/null 2>&1; then
        break
    fi
    sleep 0.25
done

if ! "$CLI_BIN" -p "$PORT" ping >/dev/null 2>&1; then
    echo "ERROR: Redis failed to start on port $PORT"
    exit 1
fi

"$CLI_BIN" -p "$PORT" FLUSHALL >/dev/null

timeout "${TIMEOUT_SEC}s" "$BENCH_BIN" -h 127.0.0.1 -p "$PORT" -n "$REQUESTS" -r "$KEYS" -d "$VALUE_BYTES" -c "$BENCH_CLIENTS" -P "$BENCH_PIPELINE" -t set --csv > "$SET_CSV"
timeout "${TIMEOUT_SEC}s" "$BENCH_BIN" -h 127.0.0.1 -p "$PORT" -n "$REQUESTS" -r "$KEYS" -d "$VALUE_BYTES" -c "$BENCH_CLIENTS" -P "$BENCH_PIPELINE" -t get --csv > "$GET_CSV"

SET_RPS="$(parse_rps SET "$SET_CSV")"
GET_RPS="$(parse_rps GET "$GET_CSV")"

{
    echo "mode=baseline"
    echo "redis_bin=$REDIS_BIN"
    echo "port=$PORT"
    echo "keys=$KEYS"
    echo "value_bytes=$VALUE_BYTES"
    echo "requests=$REQUESTS"
    echo "bench_clients=$BENCH_CLIENTS"
    echo "bench_pipeline=$BENCH_PIPELINE"
    echo "set_rps=$SET_RPS"
    echo "get_rps=$GET_RPS"
    echo "log_file=$LOG_FILE"
    echo "set_csv=$SET_CSV"
    echo "get_csv=$GET_CSV"
} > "$SUMMARY_FILE"

"$CLI_BIN" -p "$PORT" shutdown nosave >/dev/null 2>&1 || true
wait "$REDIS_PID" || true
trap - EXIT

echo "Baseline complete: $SUMMARY_FILE"
cat "$SUMMARY_FILE"
