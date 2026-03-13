#!/usr/bin/env bash
set -euo pipefail

BASELINE_REDIS_BIN="${1:-/usr/bin/redis-server}"
FARMEM_REDIS_BIN="${2:-$(pwd)/phase2_redis_direct/bin/redis-server-farmem}"
OUT_DIR="${3:-$(pwd)/phase2_memtier_eval/results/locality_sweep_$(date +%Y%m%d_%H%M%S)}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
COMPARE_SCRIPT="$SCRIPT_DIR/run_memtier_compare.sh"

if [[ ! -x "$COMPARE_SCRIPT" ]]; then
    echo "ERROR: compare runner not found/executable: $COMPARE_SCRIPT"
    exit 1
fi

CAP_MB="${CAP_MB:-16}"
DATASET_X_CAP="${DATASET_X_CAP:-4}"
VALUE_BYTES="${VALUE_BYTES:-1024}"
KEY_MIN="${KEY_MIN:-1}"
KEYS="${KEYS:-}"

REPEATS="${REPEATS:-3}"
RATIOS="${RATIOS:-1:0 1:10}"

GAUSS_STDDEV_PCT_LIST="${GAUSS_STDDEV_PCT_LIST:-5 10 20 40}"
ZIPF_EXP_LIST="${ZIPF_EXP_LIST:-0.8 1.0 1.2 1.5}"
INCLUDE_UNIFORM="${INCLUDE_UNIFORM:-1}"

RUN_TEST_TIME="${RUN_TEST_TIME:-45}"
LOAD_THREADS="${LOAD_THREADS:-2}"
LOAD_CLIENTS="${LOAD_CLIENTS:-10}"
LOAD_PIPELINE="${LOAD_PIPELINE:-1}"
RUN_THREADS="${RUN_THREADS:-4}"
RUN_CLIENTS="${RUN_CLIENTS:-25}"
RUN_PIPELINE="${RUN_PIPELINE:-11}"

BASE_PORT_START="${BASE_PORT_START:-6760}"

FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"
FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-$CAP_MB}"
FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}"
FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}"
FM_REDIS_DIRECT_WRITEPROTECT_ENABLE="${FM_REDIS_DIRECT_WRITEPROTECT_ENABLE:-1}"
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$PROJECT_ROOT/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}"

if [[ ! -x "$BASELINE_REDIS_BIN" ]]; then
    echo "ERROR: baseline redis binary not found: $BASELINE_REDIS_BIN"
    exit 1
fi
if [[ ! -x "$FARMEM_REDIS_BIN" ]]; then
    echo "ERROR: farmem redis binary not found: $FARMEM_REDIS_BIN"
    exit 1
fi

cap_bytes=$((CAP_MB * 1024 * 1024))
if [[ -z "$KEYS" ]]; then
    dataset_bytes=$((cap_bytes * DATASET_X_CAP))
    KEYS=$((dataset_bytes / VALUE_BYTES))
fi
KEY_MAX="${KEY_MAX:-$((KEY_MIN + KEYS - 1))}"
dataset_bytes=$((KEYS * VALUE_BYTES))
dataset_mib="$(awk -v b="$dataset_bytes" 'BEGIN { printf "%.2f", b / 1048576.0 }')"
cap_pages=$((CAP_MB * 256))
resident_cap_pages=$((FM_REDIS_DIRECT_RESIDENT_CAP_MB * 256))

mkdir -p "$OUT_DIR/cases"

RESULTS_CSV="$OUT_DIR/locality_runs.csv"
SUMMARY_CSV="$OUT_DIR/locality_summary.csv"
SUMMARY_MD="$OUT_DIR/locality_summary.md"

printf "run_id,repeat,ratio,locality,locality_param,key_pattern,key_stddev,key_median,key_zipf_exp,keys,value_bytes,dataset_mib,cap_mb,cap_pages,resident_cap_mb,resident_cap_pages,load_ops_base,load_ops_farmem,run_ops_base,run_ops_farmem,run_delta_pct,run_p99_base,run_p99_farmem,run_p99_delta_pct,run_p999_base,run_p999_farmem,run_p999_delta_pct,faults_total,faults_get,faults_zero,faults_wp,evictions,puts,bytes_get,bytes_put,faults_get_per_sec,evictions_per_sec,puts_per_sec,valid_farmem_run,farmem_backend_status,compare_file\n" >"$RESULTS_CSV"

to_numeric_or_nan() {
    local v="${1:-}"
    if [[ -z "$v" || "$v" == "na" ]]; then
        echo "nan"
        return
    fi
    if [[ "$v" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        echo "$v"
    else
        echo "nan"
    fi
}

per_sec_or_nan() {
    local count="$(to_numeric_or_nan "${1:-}")"
    local secs="$(to_numeric_or_nan "${2:-}")"
    awk -v c="$count" -v s="$secs" 'BEGIN {
        if (c == "nan" || s == "nan" || s <= 0) {
            print "nan";
        } else {
            printf "%.4f", c / s;
        }
    }'
}

sanitize_tag() {
    local raw="$1"
    raw="${raw//:/_}"
    raw="${raw//./p}"
    raw="${raw// /_}"
    echo "$raw"
}

run_counter=0
case_counter=0

run_case() {
    local repeat_id="$1"
    local ratio="$2"
    local locality="$3"
    local locality_param="$4"
    local key_pattern="$5"
    local key_stddev="$6"
    local key_median="$7"
    local key_zipf_exp="$8"

    run_counter=$((run_counter + 1))
    case_counter=$((case_counter + 1))

    local ratio_tag
    ratio_tag="$(sanitize_tag "$ratio")"
    local locality_tag
    locality_tag="$(sanitize_tag "$locality_param")"
    local case_dir="$OUT_DIR/cases/run_${run_counter}_rep${repeat_id}_${locality}_${locality_tag}_ratio_${ratio_tag}"
    mkdir -p "$case_dir"

    local base_port=$((BASE_PORT_START + case_counter * 2))
    local farm_port=$((BASE_PORT_START + case_counter * 2 + 1))

    echo "Run $run_counter: rep=$repeat_id ratio=$ratio locality=$locality param=$locality_param"

    KEYS="$KEYS" \
    VALUE_BYTES="$VALUE_BYTES" \
    KEY_MIN="$KEY_MIN" \
    KEY_MAX="$KEY_MAX" \
    RUN_TEST_TIME="$RUN_TEST_TIME" \
    LOAD_THREADS="$LOAD_THREADS" \
    LOAD_CLIENTS="$LOAD_CLIENTS" \
    LOAD_PIPELINE="$LOAD_PIPELINE" \
    RUN_THREADS="$RUN_THREADS" \
    RUN_CLIENTS="$RUN_CLIENTS" \
    RUN_PIPELINE="$RUN_PIPELINE" \
    RUN_RATIO="$ratio" \
    RUN_KEY_PATTERN="$key_pattern" \
    RUN_KEY_STDDEV="$key_stddev" \
    RUN_KEY_MEDIAN="$key_median" \
    RUN_KEY_ZIPF_EXP="$key_zipf_exp" \
    FM_REDIS_DIRECT_ENABLE="$FM_REDIS_DIRECT_ENABLE" \
    FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
    FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
    FM_REDIS_DIRECT_RESIDENT_CAP_MB="$FM_REDIS_DIRECT_RESIDENT_CAP_MB" \
    FM_REDIS_DIRECT_RESERVE_PAGES="$FM_REDIS_DIRECT_RESERVE_PAGES" \
    FM_REDIS_DIRECT_PREFETCH_PAGES="$FM_REDIS_DIRECT_PREFETCH_PAGES" \
    FM_REDIS_DIRECT_WRITEPROTECT_ENABLE="$FM_REDIS_DIRECT_WRITEPROTECT_ENABLE" \
    FM_FP_LIB_PATH="$FM_FP_LIB_PATH" \
    BASELINE_PORT="$base_port" \
    FARMEM_PORT="$farm_port" \
    "$COMPARE_SCRIPT" "$BASELINE_REDIS_BIN" "$FARMEM_REDIS_BIN" "$case_dir" >"$case_dir/run.log" 2>&1

    local cmp="$case_dir/compare_summary.txt"
    local load_ops_base load_ops_farmem run_ops_base run_ops_farmem run_delta
    local p99_base p99_farmem p99_delta p999_base p999_farmem p999_delta
    local faults_total faults_get faults_zero faults_wp evictions puts bytes_get bytes_put
    local valid_farmem_run farmem_backend_status

    load_ops_base="$(awk -F= '/^load_totals_ops_baseline=/{print $2}' "$cmp")"
    load_ops_farmem="$(awk -F= '/^load_totals_ops_farmem=/{print $2}' "$cmp")"
    run_ops_base="$(awk -F= '/^run_totals_ops_baseline=/{print $2}' "$cmp")"
    run_ops_farmem="$(awk -F= '/^run_totals_ops_farmem=/{print $2}' "$cmp")"
    run_delta="$(awk -F= '/^run_totals_ops_delta_pct=/{print $2}' "$cmp")"
    p99_base="$(awk -F= '/^run_p99_ms_baseline=/{print $2}' "$cmp")"
    p99_farmem="$(awk -F= '/^run_p99_ms_farmem=/{print $2}' "$cmp")"
    p99_delta="$(awk -F= '/^run_p99_ms_delta_pct=/{print $2}' "$cmp")"
    p999_base="$(awk -F= '/^run_p999_ms_baseline=/{print $2}' "$cmp")"
    p999_farmem="$(awk -F= '/^run_p999_ms_farmem=/{print $2}' "$cmp")"
    p999_delta="$(awk -F= '/^run_p999_ms_delta_pct=/{print $2}' "$cmp")"
    faults_total="$(awk -F= '/^faults_total=/{print $2}' "$cmp")"
    faults_get="$(awk -F= '/^faults_get=/{print $2}' "$cmp")"
    faults_zero="$(awk -F= '/^faults_zero=/{print $2}' "$cmp")"
    faults_wp="$(awk -F= '/^faults_wp=/{print $2}' "$cmp")"
    evictions="$(awk -F= '/^evictions=/{print $2}' "$cmp")"
    puts="$(awk -F= '/^puts=/{print $2}' "$cmp")"
    bytes_get="$(awk -F= '/^bytes_get=/{print $2}' "$cmp")"
    bytes_put="$(awk -F= '/^bytes_put=/{print $2}' "$cmp")"
    valid_farmem_run="$(awk -F= '/^valid_farmem_run=/{print $2}' "$cmp")"
    farmem_backend_status="$(awk -F= '/^farmem_backend_status=/{print $2}' "$cmp")"

    local faults_get_sec evictions_sec puts_sec
    faults_get_sec="$(per_sec_or_nan "$faults_get" "$RUN_TEST_TIME")"
    evictions_sec="$(per_sec_or_nan "$evictions" "$RUN_TEST_TIME")"
    puts_sec="$(per_sec_or_nan "$puts" "$RUN_TEST_TIME")"

    local -a row=(
        "$run_counter" "$repeat_id" "$ratio" "$locality" "$locality_param" "$key_pattern" "$key_stddev" "$key_median" "$key_zipf_exp"
        "$KEYS" "$VALUE_BYTES" "$dataset_mib" "$CAP_MB" "$cap_pages" "$FM_REDIS_DIRECT_RESIDENT_CAP_MB" "$resident_cap_pages"
        "$load_ops_base" "$load_ops_farmem" "$run_ops_base" "$run_ops_farmem" "$run_delta"
        "$p99_base" "$p99_farmem" "$p99_delta" "$p999_base" "$p999_farmem" "$p999_delta"
        "$faults_total" "$faults_get" "$faults_zero" "$faults_wp" "$evictions" "$puts" "$bytes_get" "$bytes_put"
        "$faults_get_sec" "$evictions_sec" "$puts_sec" "$valid_farmem_run" "$farmem_backend_status" "$cmp"
    )
    (
        IFS=,
        echo "${row[*]}"
    ) >>"$RESULTS_CSV"
}

for rep in $(seq 1 "$REPEATS"); do
    for ratio in $RATIOS; do
        if [[ "$INCLUDE_UNIFORM" == "1" ]]; then
            run_case "$rep" "$ratio" "uniform" "random" "R:R" "" "" ""
        fi

        local_median=$((KEY_MIN + (KEYS / 2)))
        for stddev_pct in $GAUSS_STDDEV_PCT_LIST; do
            stddev_keys=$((KEYS * stddev_pct / 100))
            if ((stddev_keys < 1)); then
                stddev_keys=1
            fi
            run_case "$rep" "$ratio" "gaussian" "stddev_${stddev_pct}pct" "G:G" "$stddev_keys" "$local_median" ""
        done

        for zipf_exp in $ZIPF_EXP_LIST; do
            run_case "$rep" "$ratio" "zipf" "exp_${zipf_exp}" "Z:Z" "" "" "$zipf_exp"
        done
    done
done

awk -F',' '
NR == 1 { next }
{
    key = $3 FS $4 FS $5;
    n[key] += 1;
    sum_run_delta[key] += ($21 + 0);
    sum_p99_delta[key] += ($24 + 0);
    sum_run_base[key] += ($19 + 0);
    sum_run_farm[key] += ($20 + 0);
    sum_p99_base[key] += ($22 + 0);
    sum_p99_farm[key] += ($23 + 0);
    if ($36 != "nan") sum_faults_get_sec[key] += ($36 + 0);
    if ($37 != "nan") sum_evictions_sec[key] += ($37 + 0);
    if ($38 != "nan") sum_puts_sec[key] += ($38 + 0);
}
END {
    print "ratio,locality,locality_param,repeats,run_ops_base_avg,run_ops_farmem_avg,run_delta_pct_avg,run_p99_base_avg,run_p99_farmem_avg,run_p99_delta_pct_avg,faults_get_per_sec_avg,evictions_per_sec_avg,puts_per_sec_avg";
    for (k in n) {
        split(k, a, FS);
        c = n[k];
        printf "%s,%s,%s,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f\n",
            a[1], a[2], a[3], c,
            sum_run_base[k] / c,
            sum_run_farm[k] / c,
            sum_run_delta[k] / c,
            sum_p99_base[k] / c,
            sum_p99_farm[k] / c,
            sum_p99_delta[k] / c,
            sum_faults_get_sec[k] / c,
            sum_evictions_sec[k] / c,
            sum_puts_sec[k] / c;
    }
}' "$RESULTS_CSV" >"$SUMMARY_CSV"

{
    echo "# Locality Sweep Summary"
    echo
    echo "- cap_mb: $CAP_MB"
    echo "- resident_cap_mb: $FM_REDIS_DIRECT_RESIDENT_CAP_MB"
    echo "- resident_cap_pages: $resident_cap_pages"
    echo "- dataset_bytes: $dataset_bytes"
    echo "- dataset_mib: $dataset_mib"
    echo "- keys: $KEYS"
    echo "- value_bytes: $VALUE_BYTES"
    echo "- repeats: $REPEATS"
    echo "- ratios: $RATIOS"
    echo "- threshold_bytes: $FM_REDIS_DIRECT_MMAP_THRESHOLD"
    echo "- reserve_pages: $FM_REDIS_DIRECT_RESERVE_PAGES"
    echo "- prefetch_pages: $FM_REDIS_DIRECT_PREFETCH_PAGES"
    echo
    echo "| Ratio | Locality | Param | Repeats | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | p99 Base | p99 Farmem | p99 Delta % | faults_get/s | evictions/s | puts/s |"
    echo "|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
    awk -F',' 'NR>1 {printf "| %s | %s | %s | %s | %.2f | %.2f | %.2f | %.3f | %.3f | %.2f | %.2f | %.2f | %.2f |\n", $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13 }' "$SUMMARY_CSV" | sort
} >"$SUMMARY_MD"

echo "Locality sweep complete:"
echo "  $RESULTS_CSV"
echo "  $SUMMARY_CSV"
echo "  $SUMMARY_MD"
