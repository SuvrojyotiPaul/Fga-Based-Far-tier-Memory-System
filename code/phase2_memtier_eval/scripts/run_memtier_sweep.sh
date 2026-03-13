#!/usr/bin/env bash
set -euo pipefail

BASELINE_REDIS_BIN="${1:-/usr/bin/redis-server}"
FARMEM_REDIS_BIN="${2:-$(pwd)/phase2_redis_direct/bin/redis-server-farmem}"
SWEEP_OUT_DIR="${3:-$(pwd)/phase2_memtier_eval/results/sweep_$(date +%Y%m%d_%H%M%S)}"

KEYS_LIST="${KEYS_LIST:-20000 80000 160000}"
CAP_MB_LIST="${CAP_MB_LIST:-8 16 32}"
VALUE_BYTES="${VALUE_BYTES:-1024}"
RUN_TEST_TIME="${RUN_TEST_TIME:-45}"
BASE_PORT_START="${BASE_PORT_START:-6700}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-1024}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"

mkdir -p "$SWEEP_OUT_DIR"

SUMMARY_CSV="$SWEEP_OUT_DIR/sweep_summary.csv"
SUMMARY_MD="$SWEEP_OUT_DIR/sweep_summary.md"

printf "case,keys,value_bytes,dataset_bytes,dataset_mib,cap_mb,cap_pages,load_ops_base,load_ops_farmem,load_delta_pct,run_ops_base,run_ops_farmem,run_delta_pct,run_p99_base,run_p99_farmem,run_p99_delta_pct,faults_total,faults_get,faults_zero,evictions,puts,bytes_get,bytes_put\n" >"$SUMMARY_CSV"

case_id=0
for keys in $KEYS_LIST; do
    for cap in $CAP_MB_LIST; do
        case_id=$((case_id + 1))
        case_dir="$SWEEP_OUT_DIR/case_${case_id}_k${keys}_c${cap}"
        mkdir -p "$case_dir"

        base_port=$((BASE_PORT_START + case_id * 2))
        farm_port=$((BASE_PORT_START + case_id * 2 + 1))

        echo "Running case_${case_id}: keys=${keys} cap=${cap}MB"
        dataset_bytes=$((keys * VALUE_BYTES))
        dataset_mib="$(awk -v b="$dataset_bytes" 'BEGIN { printf "%.2f", b / 1048576.0 }')"
        cap_pages=$((cap * 256))
        KEYS="$keys" \
        VALUE_BYTES="$VALUE_BYTES" \
        RUN_TEST_TIME="$RUN_TEST_TIME" \
        FM_REDIS_DIRECT_ENABLE=1 \
        FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
        FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
        FM_REDIS_DIRECT_RESIDENT_CAP_MB="$cap" \
        BASELINE_PORT="$base_port" \
        FARMEM_PORT="$farm_port" \
        ./phase2_memtier_eval/scripts/run_memtier_compare.sh \
            "$BASELINE_REDIS_BIN" \
            "$FARMEM_REDIS_BIN" \
            "$case_dir" >/tmp/memtier_case_${case_id}.log 2>&1

        cmp="$case_dir/compare_summary.txt"
        load_base="$(awk -F= '/^load_totals_ops_baseline=/{print $2}' "$cmp")"
        load_far="$(awk -F= '/^load_totals_ops_farmem=/{print $2}' "$cmp")"
        load_d="$(awk -F= '/^load_totals_ops_delta_pct=/{print $2}' "$cmp")"
        run_base="$(awk -F= '/^run_totals_ops_baseline=/{print $2}' "$cmp")"
        run_far="$(awk -F= '/^run_totals_ops_farmem=/{print $2}' "$cmp")"
        run_d="$(awk -F= '/^run_totals_ops_delta_pct=/{print $2}' "$cmp")"
        p99_base="$(awk -F= '/^run_p99_ms_baseline=/{print $2}' "$cmp")"
        p99_far="$(awk -F= '/^run_p99_ms_farmem=/{print $2}' "$cmp")"
        p99_d="$(awk -F= '/^run_p99_ms_delta_pct=/{print $2}' "$cmp")"
        faults_total="$(awk -F= '/^faults_total=/{print $2}' "$cmp")"
        faults_get="$(awk -F= '/^faults_get=/{print $2}' "$cmp")"
        faults_zero="$(awk -F= '/^faults_zero=/{print $2}' "$cmp")"
        evictions="$(awk -F= '/^evictions=/{print $2}' "$cmp")"
        puts="$(awk -F= '/^puts=/{print $2}' "$cmp")"
        bytes_get="$(awk -F= '/^bytes_get=/{print $2}' "$cmp")"
        bytes_put="$(awk -F= '/^bytes_put=/{print $2}' "$cmp")"

        printf "case_%d,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n" \
            "$case_id" "$keys" "$VALUE_BYTES" "$dataset_bytes" "$dataset_mib" "$cap" "$cap_pages" \
            "$load_base" "$load_far" "$load_d" \
            "$run_base" "$run_far" "$run_d" \
            "$p99_base" "$p99_far" "$p99_d" \
            "$faults_total" "$faults_get" "$faults_zero" "$evictions" "$puts" "$bytes_get" "$bytes_put" >>"$SUMMARY_CSV"
    done
done

{
    echo "# Memtier Baseline vs Farmem Sweep"
    echo
    echo "Settings: value=${VALUE_BYTES}B, run_test_time=${RUN_TEST_TIME}s, arena=${FM_REDIS_DIRECT_ARENA_MB}MB, threshold=${FM_REDIS_DIRECT_MMAP_THRESHOLD}B"
    echo
    echo "| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |"
    echo "|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|"
    awk -F',' 'NR>1 {printf "| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |\n", $2,$5,$6,$7,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21}' "$SUMMARY_CSV"
} >"$SUMMARY_MD"

echo "Memtier sweep complete:"
echo "  $SUMMARY_CSV"
echo "  $SUMMARY_MD"
