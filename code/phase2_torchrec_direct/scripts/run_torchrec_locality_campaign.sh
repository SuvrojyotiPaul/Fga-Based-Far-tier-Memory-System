#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/phase2_torchrec_direct/results/locality_campaign_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"

VENV_ACT="$ROOT_DIR/.venvs/torchrec/bin/activate"
if [[ ! -f "$VENV_ACT" ]]; then
  echo "ERROR: missing venv activate script at $VENV_ACT"
  exit 1
fi

BENCH_DIR="$ROOT_DIR/torchrec/benchmarks"
if [[ ! -f "$BENCH_DIR/ebc_benchmarks.py" ]]; then
  echo "ERROR: missing ebc_benchmarks.py at $BENCH_DIR"
  exit 1
fi

DIRECT_LIB="${FM_TORCHREC_DIRECT_LIB_PATH:-$ROOT_DIR/phase2_torchrec_direct/build/libfarmem_alloc_direct.so}"
if [[ ! -f "$DIRECT_LIB" ]]; then
  echo "ERROR: missing direct allocator library at $DIRECT_LIB"
  echo "Build it first: $ROOT_DIR/phase2_torchrec_direct/scripts/build_direct_lib.sh"
  exit 1
fi

HOTSET_LIST="${HOTSET_LIST:-1.0 0.5 0.25 0.1 0.05}"
# Defaults are intentionally compact so all points complete and emit final stats.
SCALING_NUM_TABLES="${SCALING_NUM_TABLES:-10}"
SCALING_NUM_EMBEDDINGS="${SCALING_NUM_EMBEDDINGS:-1024,8192}"
SCALING_EMBEDDING_DIMS="${SCALING_EMBEDDING_DIMS:-32}"
EPOCHS="${EPOCHS:-2}"
BATCH_SIZE="${BATCH_SIZE:-64}"
NUM_BATCHES="${NUM_BATCHES:-8}"
NUM_DENSE_FEATURES="${NUM_DENSE_FEATURES:-1024}"
TIMEOUT_S="${TIMEOUT_S:-180}"

RESULTS_CSV="$OUT_DIR/locality_results.csv"
SUMMARY_TXT="$OUT_DIR/locality_summary.txt"

cat > "$RESULTS_CSV" <<'CSV'
hotset_fraction,matched_cases,baseline_cases,farmem_cases,baseline_fused_time_s,farmem_fused_time_s,fused_delta_pct,baseline_ebc_time_s,farmem_ebc_time_s,ebc_delta_pct,moved_weight_events,farmem_faults_total,farmem_faults_get,farmem_faults_zero,farmem_evictions,farmem_puts
CSV

source "$VENV_ACT"
cd "$BENCH_DIR"

for HOTSET in $HOTSET_LIST; do
  HOTSET_TAG="$(echo "$HOTSET" | tr '.' 'p')"
  BASE_LOG="$OUT_DIR/baseline_hotset_${HOTSET_TAG}.txt"
  FARM_LOG="$OUT_DIR/farmem_hotset_${HOTSET_TAG}.txt"
  CASE_CSV="$OUT_DIR/compare_hotset_${HOTSET_TAG}.csv"
  CASE_SUMMARY="$OUT_DIR/summary_hotset_${HOTSET_TAG}.txt"

  echo "== hotset_fraction=$HOTSET baseline =="
  if [[ "$TIMEOUT_S" -gt 0 ]]; then
    PYTHONUNBUFFERED=1 timeout "${TIMEOUT_S}s" \
      python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling \
      --epochs "$EPOCHS" \
      --batch_size "$BATCH_SIZE" \
      --num_batches "$NUM_BATCHES" \
      --num_dense_features "$NUM_DENSE_FEATURES" \
      --scaling_num_tables "$SCALING_NUM_TABLES" \
      --scaling_num_embeddings "$SCALING_NUM_EMBEDDINGS" \
      --scaling_embedding_dims "$SCALING_EMBEDDING_DIMS" \
      --hotset_fraction "$HOTSET" \
      > "$BASE_LOG" 2>&1 || true
  else
    PYTHONUNBUFFERED=1 \
      python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling \
      --epochs "$EPOCHS" \
      --batch_size "$BATCH_SIZE" \
      --num_batches "$NUM_BATCHES" \
      --num_dense_features "$NUM_DENSE_FEATURES" \
      --scaling_num_tables "$SCALING_NUM_TABLES" \
      --scaling_num_embeddings "$SCALING_NUM_EMBEDDINGS" \
      --scaling_embedding_dims "$SCALING_EMBEDDING_DIMS" \
      --hotset_fraction "$HOTSET" \
      > "$BASE_LOG" 2>&1 || true
  fi

  echo "== hotset_fraction=$HOTSET farmem =="
  if [[ "$TIMEOUT_S" -gt 0 ]]; then
    PYTHONUNBUFFERED=1 \
    FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}" \
    FM_REDIS_DIRECT_USE_FPGA="${FM_REDIS_DIRECT_USE_FPGA:-1}" \
    FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}" \
    FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}" \
    FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}" \
    FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}" \
    FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}" \
    FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}" \
    LD_LIBRARY_PATH="$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API:${LD_LIBRARY_PATH:-}" \
    FM_TORCHREC_DIRECT_LIB_PATH="$DIRECT_LIB" \
    timeout "${TIMEOUT_S}s" \
      python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling --farmem_direct \
      --epochs "$EPOCHS" \
      --batch_size "$BATCH_SIZE" \
      --num_batches "$NUM_BATCHES" \
      --num_dense_features "$NUM_DENSE_FEATURES" \
      --scaling_num_tables "$SCALING_NUM_TABLES" \
      --scaling_num_embeddings "$SCALING_NUM_EMBEDDINGS" \
      --scaling_embedding_dims "$SCALING_EMBEDDING_DIMS" \
      --hotset_fraction "$HOTSET" \
      > "$FARM_LOG" 2>&1 || true
  else
    PYTHONUNBUFFERED=1 \
    FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}" \
    FM_REDIS_DIRECT_USE_FPGA="${FM_REDIS_DIRECT_USE_FPGA:-1}" \
    FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}" \
    FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}" \
    FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}" \
    FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}" \
    FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}" \
    FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}" \
    LD_LIBRARY_PATH="$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API:${LD_LIBRARY_PATH:-}" \
    FM_TORCHREC_DIRECT_LIB_PATH="$DIRECT_LIB" \
      python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling --farmem_direct \
      --epochs "$EPOCHS" \
      --batch_size "$BATCH_SIZE" \
      --num_batches "$NUM_BATCHES" \
      --num_dense_features "$NUM_DENSE_FEATURES" \
      --scaling_num_tables "$SCALING_NUM_TABLES" \
      --scaling_num_embeddings "$SCALING_NUM_EMBEDDINGS" \
      --scaling_embedding_dims "$SCALING_EMBEDDING_DIMS" \
      --hotset_fraction "$HOTSET" \
      > "$FARM_LOG" 2>&1 || true
  fi

  cd "$ROOT_DIR"
  python phase2_torchrec_direct/scripts/summarize_scaling_compare.py \
    "$BASE_LOG" "$FARM_LOG" "$CASE_CSV" > "$CASE_SUMMARY"

  python - "$ROOT_DIR" "$RESULTS_CSV" "$HOTSET" "$BASE_LOG" "$FARM_LOG" "$CASE_SUMMARY" <<'PY'
import csv
import json
import subprocess
import sys
from pathlib import Path

root, out_csv, hotset, base_log, farm_log, case_summary = sys.argv[1:]
parse_cmd = [sys.executable, str(Path(root) / "phase2_torchrec_direct/scripts/parse_torchrec_log.py")]

base = json.loads(subprocess.check_output(parse_cmd + ["--file", base_log], text=True))
farm = json.loads(subprocess.check_output(parse_cmd + ["--file", farm_log], text=True))

def fval(d, k):
    try:
        return float(d.get(k, 0.0))
    except Exception:
        return 0.0

def sval(d, k):
    v = d.get(k, "")
    if v is None:
        return ""
    return str(v)

def pct(new, old):
    if old == 0:
        return 0.0
    return (new - old) * 100.0 / old

matched = 0
for line in Path(case_summary).read_text(errors="ignore").splitlines():
    if line.startswith("matched_cases="):
        try:
            matched = int(line.split("=", 1)[1].strip())
        except Exception:
            matched = 0

base_fused = fval(base, "mean_fused_time_s")
farm_fused = fval(farm, "mean_fused_time_s")
base_ebc = fval(base, "mean_ebc_time_s")
farm_ebc = fval(farm, "mean_ebc_time_s")

row = [
    hotset,
    matched,
    int(base.get("cases_count", 0)),
    int(farm.get("cases_count", 0)),
    f"{base_fused:.9f}",
    f"{farm_fused:.9f}",
    f"{pct(farm_fused, base_fused):.3f}",
    f"{base_ebc:.9f}",
    f"{farm_ebc:.9f}",
    f"{pct(farm_ebc, base_ebc):.3f}",
    int(farm.get("moved_weight_events", 0)),
    sval(farm, "farmem_faults_total"),
    sval(farm, "farmem_faults_get"),
    sval(farm, "farmem_faults_zero"),
    sval(farm, "farmem_evictions"),
    sval(farm, "farmem_puts"),
]

with open(out_csv, "a", newline="") as fh:
    csv.writer(fh).writerow(row)
PY

  cd "$BENCH_DIR"
done

cd "$ROOT_DIR"
python - "$RESULTS_CSV" "$SUMMARY_TXT" <<'PY'
import csv
import math
import statistics
import sys
from pathlib import Path

in_csv = Path(sys.argv[1])
out_txt = Path(sys.argv[2])
rows = list(csv.DictReader(in_csv.open()))

if not rows:
    out_txt.write_text("no rows\n")
    print("no rows")
    sys.exit(0)

fused = [float(r["fused_delta_pct"]) for r in rows]
ebc = [float(r["ebc_delta_pct"]) for r in rows]

lines = []
lines.append("TorchRec locality campaign summary")
lines.append(f"cases={len(rows)}")
lines.append(
    f"fused_delta_pct mean={statistics.mean(fused):.3f} min={min(fused):.3f} max={max(fused):.3f}"
)
lines.append(
    f"ebc_delta_pct mean={statistics.mean(ebc):.3f} min={min(ebc):.3f} max={max(ebc):.3f}"
)
for r in rows:
    lines.append(
        "hotset={hotset_fraction} matched={matched_cases} "
        "fused_delta_pct={fused_delta_pct} ebc_delta_pct={ebc_delta_pct} "
        "faults_total={farmem_faults_total} evictions={farmem_evictions} puts={farmem_puts}".format(**r)
    )

text = "\n".join(lines) + "\n"
out_txt.write_text(text)
print(text, end="")
PY

echo "results_dir=$OUT_DIR"
