#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TORCHREC_REPO="${1:-$ROOT_DIR/torchrec}"
MODE="${2:-ebc_comparison_dlrm}"

BENCH_DIR="$TORCHREC_REPO/benchmarks"
LIB_PATH="${FM_TORCHREC_DIRECT_LIB_PATH:-$ROOT_DIR/phase2_torchrec_direct/build/libfarmem_alloc_direct.so}"

if [[ ! -f "$BENCH_DIR/ebc_benchmarks.py" ]]; then
  echo "ERROR: ebc_benchmarks.py not found at $BENCH_DIR"
  exit 1
fi

if [[ ! -f "$LIB_PATH" ]]; then
  echo "ERROR: farmem direct library not found: $LIB_PATH"
  echo "Build it first: $ROOT_DIR/phase2_torchrec_direct/scripts/build_direct_lib.sh"
  exit 1
fi

export FM_TORCHREC_DIRECT_LIB_PATH="$LIB_PATH"

cd "$BENCH_DIR"
python ebc_benchmarks.py --cpu_only --mode "$MODE" --farmem_direct
