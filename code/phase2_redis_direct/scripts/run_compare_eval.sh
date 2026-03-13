#!/usr/bin/env bash
set -euo pipefail

BASELINE_REDIS_BIN="${1:-/usr/bin/redis-server}"
FARMEM_REDIS_BIN="${2:-$(pwd)/phase2_redis_direct/bin/redis-server-farmem}"
OUT_DIR="${3:-$(pwd)/phase2_redis_direct/results}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

KEYS="${KEYS:-131072}"
VALUE_BYTES="${VALUE_BYTES:-1024}"
REQUESTS="${REQUESTS:-120000}"
TIMEOUT_SEC="${TIMEOUT_SEC:-180}"
BASELINE_PORT="${BASELINE_PORT:-6392}"
FARMEM_PORT="${FARMEM_PORT:-6393}"
BENCH_CLIENTS="${BENCH_CLIENTS:-4}"
BENCH_PIPELINE="${BENCH_PIPELINE:-1}"

FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-1024}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"
FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}"
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$PROJECT_ROOT/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}"

CLI_BIN="${CLI_BIN:-/usr/bin/redis-cli}"
BENCH_BIN="${BENCH_BIN:-/usr/bin/redis-benchmark}"

mkdir -p "$OUT_DIR"

if [[ ! -x "$BASELINE_REDIS_BIN" ]]; then
    echo "ERROR: baseline redis binary not found: $BASELINE_REDIS_BIN"
    exit 1
fi
if [[ ! -x "$FARMEM_REDIS_BIN" ]]; then
    echo "ERROR: farmem redis binary not found: $FARMEM_REDIS_BIN"
    echo "Hint: build/paste your patched redis-server here or pass path as arg2"
    exit 1
fi
if [[ ! -x "$CLI_BIN" || ! -x "$BENCH_BIN" ]]; then
    echo "ERROR: redis-cli or redis-benchmark missing"
    exit 1
fi

parse_rps() {
    local op="$1"
    local file="$2"
    awk -F',' -v target="$op" '$1 ~ ("\"" target "\"") {gsub(/"/, "", $2); print $2}' "$file" | tail -n1
}

run_one() {
    local mode="$1"
    local redis_bin="$2"
    local port="$3"

    local log_file="$OUT_DIR/${mode}_redis.log"
    local set_csv="$OUT_DIR/${mode}_set.csv"
    local get_csv="$OUT_DIR/${mode}_get.csv"
    local summary_file="$OUT_DIR/${mode}_summary.txt"

    if [[ "$mode" == "farmem" ]]; then
        FM_REDIS_DIRECT_ENABLE="$FM_REDIS_DIRECT_ENABLE" \
        FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
        FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
        FM_REDIS_DIRECT_RESIDENT_CAP_MB="$FM_REDIS_DIRECT_RESIDENT_CAP_MB" \
        FM_FP_LIB_PATH="$FM_FP_LIB_PATH" \
        "$redis_bin" --port "$port" --save "" --appendonly no --loglevel warning --logfile "" > "$log_file" 2>&1 &
    else
        "$redis_bin" --port "$port" --save "" --appendonly no --loglevel warning --logfile "" > "$log_file" 2>&1 &
    fi
    local redis_pid=$!

    cleanup_mode() {
        if kill -0 "$redis_pid" >/dev/null 2>&1; then
            "$CLI_BIN" -p "$port" shutdown nosave >/dev/null 2>&1 || true
            sleep 1
            kill "$redis_pid" >/dev/null 2>&1 || true
        fi
    }
    trap cleanup_mode EXIT

    for _ in $(seq 1 40); do
        if "$CLI_BIN" -p "$port" ping >/dev/null 2>&1; then
            break
        fi
        sleep 0.25
    done

    if ! "$CLI_BIN" -p "$port" ping >/dev/null 2>&1; then
        echo "ERROR: $mode redis failed to start on port $port"
        exit 1
    fi

    "$CLI_BIN" -p "$port" FLUSHALL >/dev/null

    timeout "${TIMEOUT_SEC}s" "$BENCH_BIN" -h 127.0.0.1 -p "$port" -n "$REQUESTS" -r "$KEYS" -d "$VALUE_BYTES" -c "$BENCH_CLIENTS" -P "$BENCH_PIPELINE" -t set --csv > "$set_csv"
    timeout "${TIMEOUT_SEC}s" "$BENCH_BIN" -h 127.0.0.1 -p "$port" -n "$REQUESTS" -r "$KEYS" -d "$VALUE_BYTES" -c "$BENCH_CLIENTS" -P "$BENCH_PIPELINE" -t get --csv > "$get_csv"

    local set_rps
    local get_rps
    set_rps="$(parse_rps SET "$set_csv")"
    get_rps="$(parse_rps GET "$get_csv")"

    {
        echo "mode=$mode"
        echo "redis_bin=$redis_bin"
        echo "port=$port"
        echo "keys=$KEYS"
        echo "value_bytes=$VALUE_BYTES"
        echo "requests=$REQUESTS"
        echo "bench_clients=$BENCH_CLIENTS"
        echo "bench_pipeline=$BENCH_PIPELINE"
        echo "set_rps=$set_rps"
        echo "get_rps=$get_rps"
        if [[ "$mode" == "farmem" ]]; then
            echo "fm_enable=$FM_REDIS_DIRECT_ENABLE"
            echo "fm_threshold=$FM_REDIS_DIRECT_MMAP_THRESHOLD"
            echo "fm_arena_mb=$FM_REDIS_DIRECT_ARENA_MB"
            echo "fm_resident_cap_mb=$FM_REDIS_DIRECT_RESIDENT_CAP_MB"
            echo "fm_fp_lib_path=$FM_FP_LIB_PATH"
        fi
        echo "log_file=$log_file"
        echo "set_csv=$set_csv"
        echo "get_csv=$get_csv"
    } > "$summary_file"

    "$CLI_BIN" -p "$port" shutdown nosave >/dev/null 2>&1 || true
    wait "$redis_pid" || true
    trap - EXIT

    echo "$summary_file"
}

BASE_SUMMARY="$(run_one baseline "$BASELINE_REDIS_BIN" "$BASELINE_PORT")"
FARMEM_SUMMARY="$(run_one farmem "$FARMEM_REDIS_BIN" "$FARMEM_PORT")"

BASE_SET="$(awk -F'=' '/^set_rps=/{print $2}' "$BASE_SUMMARY")"
BASE_GET="$(awk -F'=' '/^get_rps=/{print $2}' "$BASE_SUMMARY")"
FARMEM_SET="$(awk -F'=' '/^set_rps=/{print $2}' "$FARMEM_SUMMARY")"
FARMEM_GET="$(awk -F'=' '/^get_rps=/{print $2}' "$FARMEM_SUMMARY")"

SET_DELTA_PCT="$(awk -v b="$BASE_SET" -v f="$FARMEM_SET" 'BEGIN { if (b==0) print "nan"; else printf "%.2f", ((f-b)/b)*100.0 }')"
GET_DELTA_PCT="$(awk -v b="$BASE_GET" -v f="$FARMEM_GET" 'BEGIN { if (b==0) print "nan"; else printf "%.2f", ((f-b)/b)*100.0 }')"

COMPARE_FILE="$OUT_DIR/compare_summary.txt"
{
    echo "baseline_summary=$BASE_SUMMARY"
    echo "farmem_summary=$FARMEM_SUMMARY"
    echo "baseline_set_rps=$BASE_SET"
    echo "farmem_set_rps=$FARMEM_SET"
    echo "set_delta_pct=$SET_DELTA_PCT"
    echo "baseline_get_rps=$BASE_GET"
    echo "farmem_get_rps=$FARMEM_GET"
    echo "get_delta_pct=$GET_DELTA_PCT"
} > "$COMPARE_FILE"

echo "Compare complete: $COMPARE_FILE"
cat "$COMPARE_FILE"
