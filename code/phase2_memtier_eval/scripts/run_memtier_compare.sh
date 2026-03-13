#!/usr/bin/env bash
set -euo pipefail

BASELINE_REDIS_BIN="${1:-/usr/bin/redis-server}"
FARMEM_REDIS_BIN="${2:-$(pwd)/phase2_redis_direct/bin/redis-server-farmem}"
OUT_DIR="${3:-$(pwd)/phase2_memtier_eval/results/latest}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

MEMTIER_BIN="${MEMTIER_BIN:-$(command -v memtier_benchmark || true)}"
CLI_BIN="${CLI_BIN:-/usr/bin/redis-cli}"
JQ_BIN="${JQ_BIN:-$(command -v jq || true)}"

BASELINE_PORT="${BASELINE_PORT:-6671}"
FARMEM_PORT="${FARMEM_PORT:-6672}"

KEYS="${KEYS:-131072}"
VALUE_BYTES="${VALUE_BYTES:-1024}"
KEY_MIN="${KEY_MIN:-1}"
KEY_MAX="${KEY_MAX:-$((KEY_MIN + KEYS - 1))}"
DATASET_BYTES="${DATASET_BYTES:-$((KEYS * VALUE_BYTES))}"
DATASET_MIB="$(awk -v b="$DATASET_BYTES" 'BEGIN { printf "%.2f", b / 1048576.0 }')"

LOAD_THREADS="${LOAD_THREADS:-2}"
LOAD_CLIENTS="${LOAD_CLIENTS:-10}"
LOAD_PIPELINE="${LOAD_PIPELINE:-1}"
LOAD_TIMEOUT_SEC="${LOAD_TIMEOUT_SEC:-600}"

RUN_THREADS="${RUN_THREADS:-4}"
RUN_CLIENTS="${RUN_CLIENTS:-25}"
RUN_PIPELINE="${RUN_PIPELINE:-11}"
RUN_TEST_TIME="${RUN_TEST_TIME:-60}"
RUN_RATIO="${RUN_RATIO:-1:10}"
RUN_KEY_PATTERN="${RUN_KEY_PATTERN:-R:R}"
RUN_KEY_STDDEV="${RUN_KEY_STDDEV:-}"
RUN_KEY_MEDIAN="${RUN_KEY_MEDIAN:-}"
RUN_KEY_ZIPF_EXP="${RUN_KEY_ZIPF_EXP:-}"
RUN_TIMEOUT_SEC="${RUN_TIMEOUT_SEC:-600}"

FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-1024}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"
FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}"
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$PROJECT_ROOT/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}"
RESIDENT_CAP_PAGES="$((FM_REDIS_DIRECT_RESIDENT_CAP_MB * 256))"

mkdir -p "$OUT_DIR"

if [[ ! -x "$BASELINE_REDIS_BIN" ]]; then
    echo "ERROR: baseline redis binary not found: $BASELINE_REDIS_BIN"
    exit 1
fi
if [[ ! -x "$FARMEM_REDIS_BIN" ]]; then
    echo "ERROR: farmem redis binary not found: $FARMEM_REDIS_BIN"
    exit 1
fi
if [[ -z "$MEMTIER_BIN" || ! -x "$MEMTIER_BIN" ]]; then
    echo "ERROR: memtier_benchmark not found. Set MEMTIER_BIN=/path/to/memtier_benchmark"
    exit 1
fi
if [[ ! -x "$CLI_BIN" ]]; then
    echo "ERROR: redis-cli not found: $CLI_BIN"
    exit 1
fi
if [[ -z "$JQ_BIN" || ! -x "$JQ_BIN" ]]; then
    echo "ERROR: jq not found. Install jq or set JQ_BIN=/path/to/jq"
    exit 1
fi

wait_redis() {
    local port="$1"
    for _ in $(seq 1 80); do
        if "$CLI_BIN" -p "$port" ping >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.25
    done
    return 1
}

json_metric() {
    local file="$1"
    local jq_expr="$2"
    "$JQ_BIN" -r "$jq_expr // \"nan\"" "$file"
}

pct_delta() {
    local base="$1"
    local cur="$2"
    awk -v b="$base" -v c="$cur" 'BEGIN { if (b == 0) print "nan"; else printf "%.2f", ((c - b) / b) * 100.0 }'
}

parse_stats_value() {
    local line="$1"
    local key="$2"
    awk -v key="$key" '{
        for (i = 1; i <= NF; ++i) {
            split($i, a, "=")
            if (a[1] == key) {
                print a[2]
                exit
            }
        }
    }' <<<"$line"
}

run_mode() {
    local mode="$1"
    local redis_bin="$2"
    local port="$3"

    local mode_dir="$OUT_DIR/$mode"
    mkdir -p "$mode_dir"

    local redis_log="$mode_dir/redis.log"
    local load_txt="$mode_dir/load.txt"
    local load_json="$mode_dir/load.json"
    local run_txt="$mode_dir/run.txt"
    local run_json="$mode_dir/run.json"
    local summary_txt="$mode_dir/summary.txt"

    if [[ "$mode" == "farmem" ]]; then
        FM_REDIS_DIRECT_ENABLE="$FM_REDIS_DIRECT_ENABLE" \
        FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
        FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
        FM_REDIS_DIRECT_RESIDENT_CAP_MB="$FM_REDIS_DIRECT_RESIDENT_CAP_MB" \
        FM_FP_LIB_PATH="$FM_FP_LIB_PATH" \
        "$redis_bin" --port "$port" --save "" --appendonly no --loglevel warning --logfile "" >"$redis_log" 2>&1 &
    else
        "$redis_bin" --port "$port" --save "" --appendonly no --loglevel warning --logfile "" >"$redis_log" 2>&1 &
    fi
    local redis_pid=$!

    cleanup() {
        "$CLI_BIN" -p "$port" shutdown nosave >/dev/null 2>&1 || true
        if kill -0 "$redis_pid" >/dev/null 2>&1; then
            kill "$redis_pid" >/dev/null 2>&1 || true
        fi
        wait "$redis_pid" >/dev/null 2>&1 || true
    }

    if ! wait_redis "$port"; then
        echo "ERROR: $mode redis failed to start on port $port"
        cleanup
        exit 1
    fi

    "$CLI_BIN" -p "$port" FLUSHALL >/dev/null

    timeout "${LOAD_TIMEOUT_SEC}s" "$MEMTIER_BIN" \
        -s 127.0.0.1 -p "$port" \
        --protocol=redis \
        --ratio=1:0 \
        --data-size="$VALUE_BYTES" \
        --key-minimum="$KEY_MIN" --key-maximum="$KEY_MAX" \
        --key-pattern=S:S \
        --requests=allkeys \
        -t "$LOAD_THREADS" -c "$LOAD_CLIENTS" --pipeline "$LOAD_PIPELINE" \
        --hide-histogram \
        --json-out-file="$load_json" \
        --out-file="$load_txt"

    local -a run_cmd=(
        timeout "${RUN_TIMEOUT_SEC}s" "$MEMTIER_BIN"
        -s 127.0.0.1 -p "$port"
        --protocol=redis
        --ratio="$RUN_RATIO"
        --data-size="$VALUE_BYTES"
        --key-minimum="$KEY_MIN" --key-maximum="$KEY_MAX"
        --key-pattern="$RUN_KEY_PATTERN"
        -t "$RUN_THREADS" -c "$RUN_CLIENTS" --pipeline "$RUN_PIPELINE"
        --test-time="$RUN_TEST_TIME"
        --hide-histogram
        --json-out-file="$run_json"
        --out-file="$run_txt"
    )
    if [[ -n "$RUN_KEY_STDDEV" ]]; then
        run_cmd+=(--key-stddev "$RUN_KEY_STDDEV")
    fi
    if [[ -n "$RUN_KEY_MEDIAN" ]]; then
        run_cmd+=(--key-median "$RUN_KEY_MEDIAN")
    fi
    if [[ -n "$RUN_KEY_ZIPF_EXP" ]]; then
        run_cmd+=(--key-zipf-exp "$RUN_KEY_ZIPF_EXP")
    fi
    "${run_cmd[@]}"

    local load_totals_ops
    local load_p99
    local load_p999
    local run_totals_ops
    local run_sets_ops
    local run_gets_ops
    local run_p99
    local run_p999
    local stats_line=""
    local faults_total="na"
    local faults_get="na"
    local faults_zero="na"
    local faults_wp="na"
    local evictions="na"
    local puts="na"
    local bytes_get="na"
    local bytes_put="na"
    local prefetched_pages="na"
    local reserve_pages="na"
    local high_watermark="na"
    local prefetch_pages="na"
    local log_resident_cap_pages="na"
    local log_arena_pages="na"
    local log_handler_failed="na"
    local log_use_fpga_io="na"
    local writeprotect_enabled="na"
    local farmem_backend_status="n/a"
    local valid_farmem_run="1"

    load_totals_ops="$(json_metric "$load_json" '."ALL STATS"."Totals"."Ops/sec"')"
    load_p99="$(json_metric "$load_json" '."ALL STATS"."Totals"."Percentile Latencies"."p99.00"')"
    load_p999="$(json_metric "$load_json" '."ALL STATS"."Totals"."Percentile Latencies"."p99.90"')"

    run_totals_ops="$(json_metric "$run_json" '."ALL STATS"."Totals"."Ops/sec"')"
    run_sets_ops="$(json_metric "$run_json" '."ALL STATS"."Sets"."Ops/sec"')"
    run_gets_ops="$(json_metric "$run_json" '."ALL STATS"."Gets"."Ops/sec"')"
    run_p99="$(json_metric "$run_json" '."ALL STATS"."Totals"."Percentile Latencies"."p99.00"')"
    run_p999="$(json_metric "$run_json" '."ALL STATS"."Totals"."Percentile Latencies"."p99.90"')"

    cleanup

    if [[ "$mode" == "farmem" ]]; then
        if grep -q '\[farmem_direct\] FPGA-backed pager allocator enabled' "$redis_log"; then
            farmem_backend_status="fpga_active"
        elif grep -q '\[farmem_direct\] FrontPanel open failed; disabling farmem allocator' "$redis_log"; then
            farmem_backend_status="disabled_frontpanel_open"
            valid_farmem_run="0"
        elif grep -q '\[farmem_direct\] userfaultfd unavailable; falling back to libc allocator path' "$redis_log"; then
            farmem_backend_status="disabled_userfaultfd"
            valid_farmem_run="0"
        else
            farmem_backend_status="unknown"
        fi

        stats_line="$(grep '\[farmem_direct_stats\]' "$redis_log" | tail -n1 || true)"
        if [[ -n "$stats_line" ]]; then
            faults_total="$(parse_stats_value "$stats_line" "faults_total")"
            faults_get="$(parse_stats_value "$stats_line" "faults_get")"
            faults_zero="$(parse_stats_value "$stats_line" "faults_zero")"
            faults_wp="$(parse_stats_value "$stats_line" "faults_wp")"
            evictions="$(parse_stats_value "$stats_line" "evictions")"
            puts="$(parse_stats_value "$stats_line" "puts")"
            bytes_get="$(parse_stats_value "$stats_line" "bytes_get")"
            bytes_put="$(parse_stats_value "$stats_line" "bytes_put")"
            prefetched_pages="$(parse_stats_value "$stats_line" "prefetched_pages")"
            reserve_pages="$(parse_stats_value "$stats_line" "reserve_pages")"
            high_watermark="$(parse_stats_value "$stats_line" "high_watermark")"
            prefetch_pages="$(parse_stats_value "$stats_line" "prefetch_pages")"
            log_resident_cap_pages="$(parse_stats_value "$stats_line" "resident_cap_pages")"
            log_arena_pages="$(parse_stats_value "$stats_line" "arena_pages")"
            log_handler_failed="$(parse_stats_value "$stats_line" "handler_failed")"
            log_use_fpga_io="$(parse_stats_value "$stats_line" "use_fpga_io")"
            writeprotect_enabled="$(parse_stats_value "$stats_line" "writeprotect_enabled")"
        fi
    fi

    {
        echo "mode=$mode"
        echo "redis_bin=$redis_bin"
        echo "port=$port"
        echo "keys=$KEYS"
        echo "value_bytes=$VALUE_BYTES"
        echo "dataset_bytes=$DATASET_BYTES"
        echo "dataset_mib=$DATASET_MIB"
        echo "key_min=$KEY_MIN"
        echo "key_max=$KEY_MAX"
        echo "load_threads=$LOAD_THREADS"
        echo "load_clients=$LOAD_CLIENTS"
        echo "load_pipeline=$LOAD_PIPELINE"
        echo "run_threads=$RUN_THREADS"
        echo "run_clients=$RUN_CLIENTS"
        echo "run_pipeline=$RUN_PIPELINE"
        echo "run_test_time=$RUN_TEST_TIME"
        echo "run_ratio=$RUN_RATIO"
        echo "run_key_pattern=$RUN_KEY_PATTERN"
        echo "run_key_stddev=$RUN_KEY_STDDEV"
        echo "run_key_median=$RUN_KEY_MEDIAN"
        echo "run_key_zipf_exp=$RUN_KEY_ZIPF_EXP"
        if [[ "$mode" == "farmem" ]]; then
            echo "fm_enable=$FM_REDIS_DIRECT_ENABLE"
            echo "fm_threshold=$FM_REDIS_DIRECT_MMAP_THRESHOLD"
            echo "fm_arena_mb=$FM_REDIS_DIRECT_ARENA_MB"
            echo "fm_resident_cap_mb=$FM_REDIS_DIRECT_RESIDENT_CAP_MB"
            echo "resident_cap_pages=$RESIDENT_CAP_PAGES"
            echo "fm_fp_lib_path=$FM_FP_LIB_PATH"
            echo "farmem_backend_status=$farmem_backend_status"
            echo "valid_farmem_run=$valid_farmem_run"
        fi
        echo "load_totals_ops=$load_totals_ops"
        echo "load_p99_ms=$load_p99"
        echo "load_p999_ms=$load_p999"
        echo "run_totals_ops=$run_totals_ops"
        echo "run_sets_ops=$run_sets_ops"
        echo "run_gets_ops=$run_gets_ops"
        echo "run_p99_ms=$run_p99"
        echo "run_p999_ms=$run_p999"
        if [[ "$mode" == "farmem" ]]; then
            echo "faults_total=$faults_total"
            echo "faults_get=$faults_get"
            echo "faults_zero=$faults_zero"
            echo "faults_wp=$faults_wp"
            echo "evictions=$evictions"
            echo "puts=$puts"
            echo "bytes_get=$bytes_get"
            echo "bytes_put=$bytes_put"
            echo "prefetched_pages=$prefetched_pages"
            echo "reserve_pages=$reserve_pages"
            echo "high_watermark=$high_watermark"
            echo "prefetch_pages=$prefetch_pages"
            echo "log_resident_cap_pages=$log_resident_cap_pages"
            echo "log_arena_pages=$log_arena_pages"
            echo "log_handler_failed=$log_handler_failed"
            echo "log_use_fpga_io=$log_use_fpga_io"
            echo "writeprotect_enabled=$writeprotect_enabled"
        fi
        echo "redis_log=$redis_log"
        echo "load_txt=$load_txt"
        echo "load_json=$load_json"
        echo "run_txt=$run_txt"
        echo "run_json=$run_json"
    } >"$summary_txt"
}

run_mode baseline "$BASELINE_REDIS_BIN" "$BASELINE_PORT"
run_mode farmem "$FARMEM_REDIS_BIN" "$FARMEM_PORT"

BASE_SUMMARY="$OUT_DIR/baseline/summary.txt"
FARMEM_SUMMARY="$OUT_DIR/farmem/summary.txt"
COMPARE_FILE="$OUT_DIR/compare_summary.txt"

base_load_ops="$(awk -F= '/^load_totals_ops=/{print $2}' "$BASE_SUMMARY")"
farmem_load_ops="$(awk -F= '/^load_totals_ops=/{print $2}' "$FARMEM_SUMMARY")"
base_run_ops="$(awk -F= '/^run_totals_ops=/{print $2}' "$BASE_SUMMARY")"
farmem_run_ops="$(awk -F= '/^run_totals_ops=/{print $2}' "$FARMEM_SUMMARY")"
base_run_p99="$(awk -F= '/^run_p99_ms=/{print $2}' "$BASE_SUMMARY")"
farmem_run_p99="$(awk -F= '/^run_p99_ms=/{print $2}' "$FARMEM_SUMMARY")"
base_run_p999="$(awk -F= '/^run_p999_ms=/{print $2}' "$BASE_SUMMARY")"
farmem_run_p999="$(awk -F= '/^run_p999_ms=/{print $2}' "$FARMEM_SUMMARY")"
farmem_faults_total="$(awk -F= '/^faults_total=/{print $2}' "$FARMEM_SUMMARY")"
farmem_faults_get="$(awk -F= '/^faults_get=/{print $2}' "$FARMEM_SUMMARY")"
farmem_faults_zero="$(awk -F= '/^faults_zero=/{print $2}' "$FARMEM_SUMMARY")"
farmem_faults_wp="$(awk -F= '/^faults_wp=/{print $2}' "$FARMEM_SUMMARY")"
farmem_evictions="$(awk -F= '/^evictions=/{print $2}' "$FARMEM_SUMMARY")"
farmem_puts="$(awk -F= '/^puts=/{print $2}' "$FARMEM_SUMMARY")"
farmem_bytes_get="$(awk -F= '/^bytes_get=/{print $2}' "$FARMEM_SUMMARY")"
farmem_bytes_put="$(awk -F= '/^bytes_put=/{print $2}' "$FARMEM_SUMMARY")"
farmem_prefetched_pages="$(awk -F= '/^prefetched_pages=/{print $2}' "$FARMEM_SUMMARY")"
farmem_reserve_pages="$(awk -F= '/^reserve_pages=/{print $2}' "$FARMEM_SUMMARY")"
farmem_high_watermark="$(awk -F= '/^high_watermark=/{print $2}' "$FARMEM_SUMMARY")"
farmem_prefetch_pages="$(awk -F= '/^prefetch_pages=/{print $2}' "$FARMEM_SUMMARY")"
farmem_writeprotect_enabled="$(awk -F= '/^writeprotect_enabled=/{print $2}' "$FARMEM_SUMMARY")"
farmem_backend_status="$(awk -F= '/^farmem_backend_status=/{print $2}' "$FARMEM_SUMMARY")"
valid_farmem_run="$(awk -F= '/^valid_farmem_run=/{print $2}' "$FARMEM_SUMMARY")"

{
    echo "baseline_summary=$BASE_SUMMARY"
    echo "farmem_summary=$FARMEM_SUMMARY"
    echo "keys=$KEYS"
    echo "value_bytes=$VALUE_BYTES"
    echo "dataset_bytes=$DATASET_BYTES"
    echo "dataset_mib=$DATASET_MIB"
    echo "resident_cap_mb=$FM_REDIS_DIRECT_RESIDENT_CAP_MB"
    echo "resident_cap_pages=$RESIDENT_CAP_PAGES"
    echo "farmem_backend_status=$farmem_backend_status"
    echo "valid_farmem_run=$valid_farmem_run"
    echo "load_totals_ops_baseline=$base_load_ops"
    echo "load_totals_ops_farmem=$farmem_load_ops"
    echo "load_totals_ops_delta_pct=$(pct_delta "$base_load_ops" "$farmem_load_ops")"
    echo "run_totals_ops_baseline=$base_run_ops"
    echo "run_totals_ops_farmem=$farmem_run_ops"
    echo "run_totals_ops_delta_pct=$(pct_delta "$base_run_ops" "$farmem_run_ops")"
    echo "run_p99_ms_baseline=$base_run_p99"
    echo "run_p99_ms_farmem=$farmem_run_p99"
    echo "run_p99_ms_delta_pct=$(pct_delta "$base_run_p99" "$farmem_run_p99")"
    echo "run_p999_ms_baseline=$base_run_p999"
    echo "run_p999_ms_farmem=$farmem_run_p999"
    echo "run_p999_ms_delta_pct=$(pct_delta "$base_run_p999" "$farmem_run_p999")"
    echo "faults_total=$farmem_faults_total"
    echo "faults_get=$farmem_faults_get"
    echo "faults_zero=$farmem_faults_zero"
    echo "faults_wp=$farmem_faults_wp"
    echo "evictions=$farmem_evictions"
    echo "puts=$farmem_puts"
    echo "bytes_get=$farmem_bytes_get"
    echo "bytes_put=$farmem_bytes_put"
    echo "prefetched_pages=$farmem_prefetched_pages"
    echo "reserve_pages=$farmem_reserve_pages"
    echo "high_watermark=$farmem_high_watermark"
    echo "prefetch_pages=$farmem_prefetch_pages"
    echo "writeprotect_enabled=$farmem_writeprotect_enabled"
} >"$COMPARE_FILE"

echo "Memtier compare complete: $COMPARE_FILE"
cat "$COMPARE_FILE"
