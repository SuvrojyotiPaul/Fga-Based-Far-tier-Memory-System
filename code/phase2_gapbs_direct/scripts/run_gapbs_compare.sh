#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD_SCRIPT="$ROOT_DIR/phase2_gapbs_direct/scripts/build_gapbs_direct.sh"
BASE_BIN_DIR="$ROOT_DIR/phase2_gapbs_direct/build/baseline"
FARM_BIN_DIR="$ROOT_DIR/phase2_gapbs_direct/build/farmem"

OUT_DIR="${1:-$ROOT_DIR/phase2_gapbs_direct/results/gapbs_compare_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"/{baseline,farmem}

SCALES="${SCALES:-18 19 20}"
BFS_TRIALS="${BFS_TRIALS:-3}"
PR_ITERS="${PR_ITERS:-20}"

FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}"
FM_REDIS_DIRECT_USE_FPGA="${FM_REDIS_DIRECT_USE_FPGA:-1}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"
FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}"
FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}"
FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}"
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}"

"$BUILD_SCRIPT"

run_one() {
  local mode="$1"
  local kernel="$2"
  local scale="$3"
  local out_file="$4"
  local bin_dir="$BASE_BIN_DIR"
  if [[ "$mode" == "farmem" ]]; then
    bin_dir="$FARM_BIN_DIR"
  fi

  local cmd=("$bin_dir/$kernel")
  if [[ "$kernel" == "bfs" ]]; then
    cmd+=(-g "$scale" -n "$BFS_TRIALS")
  elif [[ "$kernel" == "pr" ]]; then
    cmd+=(-g "$scale" -i "$PR_ITERS")
  else
    echo "ERROR: unknown kernel $kernel"
    exit 1
  fi

  if [[ "$mode" == "baseline" ]]; then
    "${cmd[@]}" > "$out_file" 2>&1
  else
    FM_REDIS_DIRECT_ENABLE="$FM_REDIS_DIRECT_ENABLE" \
    FM_REDIS_DIRECT_USE_FPGA="$FM_REDIS_DIRECT_USE_FPGA" \
    FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
    FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
    FM_REDIS_DIRECT_RESIDENT_CAP_MB="$FM_REDIS_DIRECT_RESIDENT_CAP_MB" \
    FM_REDIS_DIRECT_RESERVE_PAGES="$FM_REDIS_DIRECT_RESERVE_PAGES" \
    FM_REDIS_DIRECT_PREFETCH_PAGES="$FM_REDIS_DIRECT_PREFETCH_PAGES" \
    FM_FP_LIB_PATH="$FM_FP_LIB_PATH" \
    "${cmd[@]}" > "$out_file" 2>&1
  fi
}

for scale in $SCALES; do
  run_one baseline bfs "$scale" "$OUT_DIR/baseline/bfs_g${scale}.txt"
  run_one farmem bfs "$scale" "$OUT_DIR/farmem/bfs_g${scale}.txt"
  run_one baseline pr "$scale" "$OUT_DIR/baseline/pr_g${scale}.txt"
  run_one farmem pr "$scale" "$OUT_DIR/farmem/pr_g${scale}.txt"
done

python3 - "$OUT_DIR" "$SCALES" <<'PY'
import re
import sys
from pathlib import Path

out_dir = Path(sys.argv[1])
scales = [int(x) for x in sys.argv[2].split()]

time_patterns = [
    re.compile(r"^Average Time:\s*([0-9]*\.?[0-9]+)", re.MULTILINE),
    re.compile(r"^Trial Time:\s*([0-9]*\.?[0-9]+)", re.MULTILINE),
    re.compile(r"^Time:\s*([0-9]*\.?[0-9]+)", re.MULTILINE),
]

stats_pat = re.compile(r"\[farmem_direct_stats\]\s+(.*)")

def parse_time(path: Path):
    txt = path.read_text(errors="replace")
    for pat in time_patterns:
        vals = [float(m.group(1)) for m in pat.finditer(txt)]
        if vals:
            if pat.pattern.startswith("^Average Time"):
                return vals[-1]
            return sum(vals) / len(vals)
    return None

def parse_stats(path: Path):
    out = {}
    txt = path.read_text(errors="replace")
    for line in txt.splitlines():
        m = stats_pat.search(line)
        if not m:
            continue
        for tok in m.group(1).split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                out[k] = v
    return out

def pct(new, old):
    if old is None or new is None or old == 0:
        return None
    return (new - old) * 100.0 / old

rows = []
for scale in scales:
    for kernel in ("bfs", "pr"):
        base_file = out_dir / "baseline" / f"{kernel}_g{scale}.txt"
        farm_file = out_dir / "farmem" / f"{kernel}_g{scale}.txt"
        base_t = parse_time(base_file)
        farm_t = parse_time(farm_file)
        stats = parse_stats(farm_file)
        rows.append({
            "kernel": kernel,
            "scale": scale,
            "baseline_time_s": base_t,
            "farmem_time_s": farm_t,
            "delta_pct": pct(farm_t, base_t),
            "faults_get": int(stats.get("faults_get", "0")),
            "evictions": int(stats.get("evictions", "0")),
            "puts": int(stats.get("puts", "0")),
            "handler_failed": int(stats.get("handler_failed", "0")),
        })

csv_path = out_dir / "summary.csv"
md_path = out_dir / "summary.md"

with csv_path.open("w", encoding="utf-8") as f:
    f.write("kernel,scale,baseline_time_s,farmem_time_s,delta_pct,faults_get,evictions,puts,handler_failed\n")
    for r in rows:
        b = "" if r["baseline_time_s"] is None else f"{r['baseline_time_s']:.6f}"
        fm = "" if r["farmem_time_s"] is None else f"{r['farmem_time_s']:.6f}"
        d = "" if r["delta_pct"] is None else f"{r['delta_pct']:+.3f}"
        f.write(
            f"{r['kernel']},{r['scale']},{b},{fm},{d},{r['faults_get']},{r['evictions']},{r['puts']},{r['handler_failed']}\n"
        )

lines = []
lines.append("# GAPBS Direct Compare (Baseline vs Farmem)")
lines.append("")
lines.append("| kernel | scale (2^N vertices) | baseline time (s) | farmem time (s) | delta % | faults_get | evictions | puts | handler_failed |")
lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
for r in rows:
    b = "NA" if r["baseline_time_s"] is None else f"{r['baseline_time_s']:.6f}"
    fm = "NA" if r["farmem_time_s"] is None else f"{r['farmem_time_s']:.6f}"
    d = "NA" if r["delta_pct"] is None else f"{r['delta_pct']:+.3f}"
    lines.append(
        f"| {r['kernel']} | {r['scale']} | {b} | {fm} | {d} | {r['faults_get']} | {r['evictions']} | {r['puts']} | {r['handler_failed']} |"
    )
md_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

print(f"summary_csv={csv_path}")
print(f"summary_md={md_path}")
PY

echo "results_dir=$OUT_DIR"
