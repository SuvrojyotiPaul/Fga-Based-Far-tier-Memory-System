#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/phase2_torchrec_direct/results/fused_only_compare_over_cap_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"

VENV_ACT="$ROOT_DIR/.venvs/torchrec/bin/activate"
if [[ ! -f "$VENV_ACT" ]]; then
  echo "ERROR: missing venv activate script: $VENV_ACT"
  exit 1
fi

BENCH_DIR="$ROOT_DIR/torchrec/benchmarks"
if [[ ! -f "$BENCH_DIR/ebc_benchmarks_utils.py" ]]; then
  echo "ERROR: missing benchmark utils under $BENCH_DIR"
  exit 1
fi

DIRECT_LIB="${FM_TORCHREC_DIRECT_LIB_PATH:-$ROOT_DIR/phase2_torchrec_direct/build/libfarmem_alloc_direct.so}"
if [[ ! -f "$DIRECT_LIB" ]]; then
  echo "ERROR: missing direct allocator library: $DIRECT_LIB"
  exit 1
fi

TABLES="${TABLES:-10}"
EMBED_DIM="${EMBED_DIM:-64}"
NUM_EMBEDDINGS="${NUM_EMBEDDINGS:-32768}"
BATCH_SIZE="${BATCH_SIZE:-64}"
NUM_BATCHES="${NUM_BATCHES:-8}"
EPOCHS="${EPOCHS:-2}"
HOTSET="${HOTSET:-1.0}"
CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}"

BASE_STDOUT="$OUT_DIR/baseline_stdout.txt"
BASE_STDERR="$OUT_DIR/baseline_stderr.txt"
BASE_TIME="$OUT_DIR/baseline_time.txt"
FARM_STDOUT="$OUT_DIR/farmem_stdout.txt"
FARM_STDERR="$OUT_DIR/farmem_stderr.txt"
FARM_TIME="$OUT_DIR/farmem_time.txt"
SUMMARY="$OUT_DIR/compare_summary.md"

source "$VENV_ACT"
cd "$BENCH_DIR"

/usr/bin/time -v bash -lc "
  source \"$VENV_ACT\"
  cd \"$BENCH_DIR\"
  python - <<'PY' > \"$BASE_STDOUT\" 2> \"$BASE_STDERR\"
import torch
import ebc_benchmarks_utils
from torchrec.modules.embedding_configs import EmbeddingBagConfig
from torchrec.modules.fused_embedding_modules import FusedEmbeddingBagCollection

num_tables = int(${TABLES})
embedding_dim = int(${EMBED_DIM})
num_embeddings = int(${NUM_EMBEDDINGS})
batch_size = int(${BATCH_SIZE})
num_batches = int(${NUM_BATCHES})
epochs = int(${EPOCHS})
hotset = float(${HOTSET})

bytes_total = num_tables * num_embeddings * embedding_dim * 4
print(f\"mode=baseline\")
print(f\"workload_bytes={bytes_total}\")
print(f\"workload_mib={bytes_total/(1024*1024):.2f}\")

cfgs = [
    EmbeddingBagConfig(
        name=f\"ebc_{i}\",
        embedding_dim=embedding_dim,
        num_embeddings=num_embeddings,
        feature_names=[f\"ebc_{i}_feat_1\"],
    )
    for i in range(num_tables)
]

model = FusedEmbeddingBagCollection(
    tables=cfgs,
    optimizer_type=torch.optim.SGD,
    optimizer_kwargs={\"lr\": 0.02},
    device=torch.device(\"cpu\"),
)

dataset = ebc_benchmarks_utils.get_random_dataset(
    batch_size=batch_size,
    num_batches=num_batches,
    num_dense_features=1024,
    embedding_bag_configs=cfgs,
    hotset_fraction=hotset,
)

avg, std = ebc_benchmarks_utils.train(
    model=model,
    optimizer=None,
    dataset=dataset,
    device=torch.device(\"cpu\"),
    epochs=epochs,
)
print(f\"fused_time_avg_s={avg}\")
print(f\"fused_time_std_s={std}\")
PY
" > "$BASE_TIME" 2>&1

/usr/bin/time -v bash -lc "
  source \"$VENV_ACT\"
  cd \"$BENCH_DIR\"
  FM_REDIS_DIRECT_ENABLE=1
  FM_REDIS_DIRECT_USE_FPGA=${FM_REDIS_DIRECT_USE_FPGA:-1}
  FM_REDIS_DIRECT_MMAP_THRESHOLD=${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}
  FM_REDIS_DIRECT_ARENA_MB=${FM_REDIS_DIRECT_ARENA_MB:-512}
  FM_REDIS_DIRECT_RESIDENT_CAP_MB=${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}
  FM_REDIS_DIRECT_RESERVE_PAGES=${FM_REDIS_DIRECT_RESERVE_PAGES:-32}
  FM_REDIS_DIRECT_PREFETCH_PAGES=${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}
  FM_FP_LIB_PATH=${FM_FP_LIB_PATH:-$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}
  export FM_REDIS_DIRECT_ENABLE FM_REDIS_DIRECT_USE_FPGA FM_REDIS_DIRECT_MMAP_THRESHOLD FM_REDIS_DIRECT_ARENA_MB FM_REDIS_DIRECT_RESIDENT_CAP_MB FM_REDIS_DIRECT_RESERVE_PAGES FM_REDIS_DIRECT_PREFETCH_PAGES FM_FP_LIB_PATH
  export LD_LIBRARY_PATH=\"$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API:\${LD_LIBRARY_PATH:-}\"
  export FM_TORCHREC_DIRECT_LIB_PATH=\"$DIRECT_LIB\"
  python - <<'PY' > \"$FARM_STDOUT\" 2> \"$FARM_STDERR\"
import torch
import ebc_benchmarks_utils
from torchrec.modules.embedding_configs import EmbeddingBagConfig
from torchrec.modules.fused_embedding_modules import FusedEmbeddingBagCollection
from farmem_direct_allocator import move_embedding_weights_to_farmem

num_tables = int(${TABLES})
embedding_dim = int(${EMBED_DIM})
num_embeddings = int(${NUM_EMBEDDINGS})
batch_size = int(${BATCH_SIZE})
num_batches = int(${NUM_BATCHES})
epochs = int(${EPOCHS})
hotset = float(${HOTSET})
lib_path = \"${DIRECT_LIB}\"

bytes_total = num_tables * num_embeddings * embedding_dim * 4
print(f\"mode=farmem\")
print(f\"workload_bytes={bytes_total}\")
print(f\"workload_mib={bytes_total/(1024*1024):.2f}\")

cfgs = [
    EmbeddingBagConfig(
        name=f\"ebc_{i}\",
        embedding_dim=embedding_dim,
        num_embeddings=num_embeddings,
        feature_names=[f\"ebc_{i}_feat_1\"],
    )
    for i in range(num_tables)
]

model = FusedEmbeddingBagCollection(
    tables=cfgs,
    optimizer_type=torch.optim.SGD,
    optimizer_kwargs={\"lr\": 0.02},
    device=torch.device(\"cpu\"),
)

moved = move_embedding_weights_to_farmem(model, lib_path)
print(f\"moved_weights={moved}\")

dataset = ebc_benchmarks_utils.get_random_dataset(
    batch_size=batch_size,
    num_batches=num_batches,
    num_dense_features=1024,
    embedding_bag_configs=cfgs,
    hotset_fraction=hotset,
)

avg, std = ebc_benchmarks_utils.train(
    model=model,
    optimizer=None,
    dataset=dataset,
    device=torch.device(\"cpu\"),
    epochs=epochs,
)
print(f\"fused_time_avg_s={avg}\")
print(f\"fused_time_std_s={std}\")
PY
" > "$FARM_TIME" 2>&1

BASE_AVG="$(awk -F= '/fused_time_avg_s=/{print $2}' "$BASE_STDOUT" | tail -n1)"
FARM_AVG="$(awk -F= '/fused_time_avg_s=/{print $2}' "$FARM_STDOUT" | tail -n1)"
BASE_RSS_KB="$(awk -F: '/Maximum resident set size/{gsub(/^[ \t]+/,"",$2); print $2}' "$BASE_TIME" | tail -n1)"
FARM_RSS_KB="$(awk -F: '/Maximum resident set size/{gsub(/^[ \t]+/,"",$2); print $2}' "$FARM_TIME" | tail -n1)"
FARM_STATS="$(grep -E '\[farmem_direct_stats\]' "$FARM_STDERR" | tail -n1 || true)"
WORKLOAD_MIB="$(awk -F= '/workload_mib=/{print $2}' "$BASE_STDOUT" | tail -n1)"

python - "$BASE_AVG" "$FARM_AVG" "$BASE_RSS_KB" "$FARM_RSS_KB" "$WORKLOAD_MIB" "$CAP_MB" "$FARM_STATS" "$SUMMARY" <<'PY'
import sys

base_avg = float(sys.argv[1]) if sys.argv[1] else 0.0
farm_avg = float(sys.argv[2]) if sys.argv[2] else 0.0
base_rss_kb = float(sys.argv[3]) if sys.argv[3] else 0.0
farm_rss_kb = float(sys.argv[4]) if sys.argv[4] else 0.0
workload_mib = float(sys.argv[5]) if sys.argv[5] else 0.0
cap_mb = float(sys.argv[6]) if sys.argv[6] else 16.0
farm_stats = sys.argv[7]
summary_path = sys.argv[8]

delta_pct = 0.0 if base_avg == 0 else (farm_avg - base_avg) * 100.0 / base_avg

lines = []
lines.append("# Fused-Only Baseline vs Farmem (Over-Cap)")
lines.append("")
lines.append("## Workload")
lines.append(f"- Raw fused embedding weights: `{workload_mib:.2f} MiB`")
lines.append(f"- Farmem near-memory cap: `{cap_mb:.2f} MiB`")
if cap_mb > 0:
    lines.append(f"- Over-cap ratio: `{workload_mib/cap_mb:.2f}x`")
lines.append("")
lines.append("## Timing")
lines.append(f"- Baseline fused avg: `{base_avg:.9f} s`")
lines.append(f"- Farmem fused avg: `{farm_avg:.9f} s`")
lines.append(f"- Delta (farmem vs baseline): `{delta_pct:+.3f}%`")
lines.append("")
lines.append("## Peak Process DRAM (RSS)")
lines.append(f"- Baseline RSS: `{base_rss_kb/1024.0:.1f} MiB`")
lines.append(f"- Farmem RSS: `{farm_rss_kb/1024.0:.1f} MiB`")
lines.append("")
lines.append("## Farmem Runtime Stats")
if farm_stats:
    lines.append(f"- `{farm_stats}`")
else:
    lines.append("- `(farmem stats line not found)`")
lines.append("")
lines.append("## Files")
lines.append("- `baseline_stdout.txt`, `baseline_stderr.txt`, `baseline_time.txt`")
lines.append("- `farmem_stdout.txt`, `farmem_stderr.txt`, `farmem_time.txt`")

with open(summary_path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
print("\n".join(lines))
PY

echo "results_dir=$OUT_DIR"
