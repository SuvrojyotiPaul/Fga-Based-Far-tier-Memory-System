#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/phase2_torchrec_direct/results/compare_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"

VENV_ACT="$ROOT_DIR/.venvs/torchrec/bin/activate"
if [[ ! -f "$VENV_ACT" ]]; then
  echo "ERROR: missing venv activate script at $VENV_ACT"
  exit 1
fi

BASE_OUT="$OUT_DIR/baseline_scaling.txt"
FARM_OUT="$OUT_DIR/farmem_scaling.txt"
CSV_OUT="$OUT_DIR/compare_scaling.csv"
SUMMARY_OUT="$OUT_DIR/summary.txt"

TIMEOUT_S="${TIMEOUT_S:-35}"

source "$VENV_ACT"

cd "$ROOT_DIR/torchrec/benchmarks"
echo "[1/3] baseline scaling run (timeout ${TIMEOUT_S}s)"
PYTHONUNBUFFERED=1 timeout "${TIMEOUT_S}s" \
  python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling \
  > "$BASE_OUT" 2>&1 || true

echo "[2/3] farmem direct scaling run (timeout ${TIMEOUT_S}s)"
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
FM_TORCHREC_DIRECT_LIB_PATH="${FM_TORCHREC_DIRECT_LIB_PATH:-$ROOT_DIR/phase2_torchrec_direct/build/libfarmem_alloc_direct.so}" \
timeout "${TIMEOUT_S}s" \
  python ebc_benchmarks.py --cpu_only --mode ebc_comparison_scaling --farmem_direct \
  > "$FARM_OUT" 2>&1 || true

echo "[3/3] parse + summarize"
cd "$ROOT_DIR"
python phase2_torchrec_direct/scripts/summarize_scaling_compare.py \
  "$BASE_OUT" "$FARM_OUT" "$CSV_OUT" > "$SUMMARY_OUT"

echo "results_dir=$OUT_DIR"
echo "summary:"
cat "$SUMMARY_OUT"
