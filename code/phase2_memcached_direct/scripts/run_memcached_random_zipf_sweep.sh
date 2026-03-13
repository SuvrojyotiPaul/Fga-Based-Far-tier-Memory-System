#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/phase2_memcached_direct/results/random_zipf_sweep_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR/raw"

REPEATS="${REPEATS:-3}"
KEYS_LIST="${KEYS_LIST:-20000 40000 80000}"
ZIPF_EXP="${ZIPF_EXP:-1.2}"
DATA_SIZE="${DATA_SIZE:-1024}"

# Keep farmem config fixed for apples-to-apples comparison.
FM_CAP_MB="${FM_CAP_MB:-16}"
FM_ARENA_MB="${FM_ARENA_MB:-512}"
FM_THRESHOLD="${FM_THRESHOLD:-768}"
FM_RESERVE_PAGES="${FM_RESERVE_PAGES:-32}"
FM_PREFETCH_PAGES="${FM_PREFETCH_PAGES:-0}"

# memtier/memcached run controls.
MEMCACHED_MEM_MB="${MEMCACHED_MEM_MB:-512}"
RUN_TIME_S="${RUN_TIME_S:-10}"
RUN_THREADS="${RUN_THREADS:-1}"
RUN_CLIENTS="${RUN_CLIENTS:-1}"
RUN_PIPELINE="${RUN_PIPELINE:-1}"
RUN_RATIO="${RUN_RATIO:-1:10}"
LOAD_TIMEOUT_S="${LOAD_TIMEOUT_S:-240}"
RUN_TIMEOUT_S="${RUN_TIMEOUT_S:-240}"

RAW_CSV="$OUT_DIR/raw_results.csv"
SUMMARY_CSV="$OUT_DIR/summary.csv"
SUMMARY_MD="$OUT_DIR/summary.md"
CONFIG_TXT="$OUT_DIR/config.txt"

cat > "$CONFIG_TXT" <<EOF
repeats=$REPEATS
keys_list=$KEYS_LIST
zipf_exp=$ZIPF_EXP
data_size_bytes=$DATA_SIZE
farmem_resident_cap_mb=$FM_CAP_MB
farmem_arena_mb=$FM_ARENA_MB
farmem_threshold_bytes=$FM_THRESHOLD
farmem_reserve_pages=$FM_RESERVE_PAGES
farmem_prefetch_pages=$FM_PREFETCH_PAGES
memcached_mem_mb=$MEMCACHED_MEM_MB
run_time_s=$RUN_TIME_S
run_threads=$RUN_THREADS
run_clients=$RUN_CLIENTS
run_pipeline=$RUN_PIPELINE
run_ratio=$RUN_RATIO
load_timeout_s=$LOAD_TIMEOUT_S
run_timeout_s=$RUN_TIMEOUT_S
EOF

echo "pattern,key_count,dataset_mb,repeat,baseline_ops_sec,farmem_ops_sec,ops_delta_pct,baseline_p99_ms,farmem_p99_ms,p99_delta_pct,faults_total,faults_get,faults_zero,faults_wp,evictions,puts" > "$RAW_CSV"

append_row_from_summary_json() {
  local pattern="$1"
  local keys="$2"
  local rep="$3"
  local summary_json="$4"
  python3 - "$pattern" "$keys" "$rep" "$DATA_SIZE" "$summary_json" <<'PY'
import json
import sys

pattern = sys.argv[1]
keys = int(sys.argv[2])
rep = int(sys.argv[3])
data_size = int(sys.argv[4])
summary_path = sys.argv[5]

with open(summary_path, "r", encoding="utf-8") as f:
    s = json.load(f)

dataset_mb = keys * data_size / (1024.0 * 1024.0)

print(
    f"{pattern},{keys},{dataset_mb:.3f},{rep},"
    f"{s.get('baseline_ops_sec', 0.0)},{s.get('farmem_ops_sec', 0.0)},{s.get('ops_delta_pct', 0.0)},"
    f"{s.get('baseline_p99_ms', 0.0)},{s.get('farmem_p99_ms', 0.0)},{s.get('p99_delta_pct', 0.0)},"
    f"{s.get('farmem_faults_total', 0)},{s.get('farmem_faults_get', 0)},{s.get('farmem_faults_zero', 0)},{s.get('farmem_faults_wp', 0)},"
    f"{s.get('farmem_evictions', 0)},{s.get('farmem_puts', 0)}"
)
PY
}

for pattern in random zipf; do
  run_key_pattern="R:R"
  run_key_zipf_exp=""
  if [[ "$pattern" == "zipf" ]]; then
    run_key_pattern="Z:Z"
    run_key_zipf_exp="$ZIPF_EXP"
  fi

  for keys in $KEYS_LIST; do
    for rep in $(seq 1 "$REPEATS"); do
      case_dir="$OUT_DIR/raw/${pattern}_k${keys}_r${rep}"
      mkdir -p "$case_dir"
      echo "== pattern=$pattern keys=$keys repeat=$rep =="

      FM_REDIS_DIRECT_USE_FPGA=1 \
      FM_REDIS_DIRECT_ENABLE=1 \
      FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_THRESHOLD" \
      FM_REDIS_DIRECT_ARENA_MB="$FM_ARENA_MB" \
      FM_REDIS_DIRECT_RESIDENT_CAP_MB="$FM_CAP_MB" \
      FM_REDIS_DIRECT_RESERVE_PAGES="$FM_RESERVE_PAGES" \
      FM_REDIS_DIRECT_PREFETCH_PAGES="$FM_PREFETCH_PAGES" \
      MEMCACHED_MEM_MB="$MEMCACHED_MEM_MB" \
      DATA_SIZE="$DATA_SIZE" \
      KEY_MIN=1 \
      KEY_MAX="$keys" \
      LOAD_REQUESTS="$keys" \
      RUN_TIME_S="$RUN_TIME_S" \
      RUN_THREADS="$RUN_THREADS" \
      RUN_CLIENTS="$RUN_CLIENTS" \
      RUN_PIPELINE="$RUN_PIPELINE" \
      RUN_RATIO="$RUN_RATIO" \
      RUN_KEY_PATTERN="$run_key_pattern" \
      RUN_KEY_ZIPF_EXP="$run_key_zipf_exp" \
      LOAD_TIMEOUT_S="$LOAD_TIMEOUT_S" \
      RUN_TIMEOUT_S="$RUN_TIMEOUT_S" \
      "$ROOT_DIR/phase2_memcached_direct/scripts/run_memcached_compare.sh" "$case_dir"

      if [[ ! -f "$case_dir/summary.json" ]]; then
        echo "ERROR: missing $case_dir/summary.json"
        exit 1
      fi
      append_row_from_summary_json "$pattern" "$keys" "$rep" "$case_dir/summary.json" >> "$RAW_CSV"
    done
  done
done

python3 - "$RAW_CSV" "$SUMMARY_CSV" "$SUMMARY_MD" "$REPEATS" <<'PY'
import csv
import statistics
import sys
from collections import defaultdict
from pathlib import Path

raw_csv = Path(sys.argv[1])
summary_csv = Path(sys.argv[2])
summary_md = Path(sys.argv[3])
repeats = int(sys.argv[4])

rows = list(csv.DictReader(raw_csv.open()))
groups = defaultdict(list)
for r in rows:
    groups[(r["pattern"], int(r["key_count"]))].append(r)

fieldnames = [
    "pattern",
    "key_count",
    "dataset_mb",
    "repeats",
    "baseline_ops_sec_median",
    "farmem_ops_sec_median",
    "ops_delta_pct_median",
    "baseline_p99_ms_median",
    "farmem_p99_ms_median",
    "p99_delta_pct_median",
    "faults_total_median",
    "faults_get_median",
    "faults_zero_median",
    "faults_wp_median",
    "evictions_median",
    "puts_median",
]

out_rows = []
for (pattern, key_count), g in sorted(groups.items(), key=lambda x: (x[0][0], x[0][1])):
    def med_float(col):
        return statistics.median(float(x[col]) for x in g)
    def med_int(col):
        return int(round(statistics.median(float(x[col]) for x in g)))
    dataset_mb = statistics.median(float(x["dataset_mb"]) for x in g)
    out_rows.append({
        "pattern": pattern,
        "key_count": key_count,
        "dataset_mb": f"{dataset_mb:.3f}",
        "repeats": len(g),
        "baseline_ops_sec_median": f"{med_float('baseline_ops_sec'):.2f}",
        "farmem_ops_sec_median": f"{med_float('farmem_ops_sec'):.2f}",
        "ops_delta_pct_median": f"{med_float('ops_delta_pct'):+.3f}",
        "baseline_p99_ms_median": f"{med_float('baseline_p99_ms'):.3f}",
        "farmem_p99_ms_median": f"{med_float('farmem_p99_ms'):.3f}",
        "p99_delta_pct_median": f"{med_float('p99_delta_pct'):+.3f}",
        "faults_total_median": med_int("faults_total"),
        "faults_get_median": med_int("faults_get"),
        "faults_zero_median": med_int("faults_zero"),
        "faults_wp_median": med_int("faults_wp"),
        "evictions_median": med_int("evictions"),
        "puts_median": med_int("puts"),
    })

with summary_csv.open("w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fieldnames)
    w.writeheader()
    for r in out_rows:
        w.writerow(r)

lines = []
lines.append("# Memcached Random vs Zipf Sweep (Median Across Repeats)")
lines.append("")
lines.append(f"- repeats per point: `{repeats}`")
lines.append("")
lines.append("| pattern | keys | dataset MB | baseline ops/s | farmem ops/s | ops delta % | baseline p99 ms | farmem p99 ms | p99 delta % | faults_get | evictions | puts |")
lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
for r in out_rows:
    lines.append(
        f"| {r['pattern']} | {r['key_count']} | {r['dataset_mb']} | {r['baseline_ops_sec_median']} | "
        f"{r['farmem_ops_sec_median']} | {r['ops_delta_pct_median']} | {r['baseline_p99_ms_median']} | "
        f"{r['farmem_p99_ms_median']} | {r['p99_delta_pct_median']} | {r['faults_get_median']} | "
        f"{r['evictions_median']} | {r['puts_median']} |"
    )

summary_md.write_text("\n".join(lines) + "\n", encoding="utf-8")
print(f"summary_csv={summary_csv}")
print(f"summary_md={summary_md}")
PY

echo "raw_csv=$RAW_CSV"
echo "summary_csv=$SUMMARY_CSV"
echo "summary_md=$SUMMARY_MD"
echo "results_dir=$OUT_DIR"
