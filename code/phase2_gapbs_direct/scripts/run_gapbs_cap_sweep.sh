#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD_SCRIPT="$ROOT_DIR/phase2_gapbs_direct/scripts/build_gapbs_direct.sh"
BASE_BIN_DIR="$ROOT_DIR/phase2_gapbs_direct/build/baseline"
FARM_BIN_DIR="$ROOT_DIR/phase2_gapbs_direct/build/farmem"

OUT_DIR="${1:-$ROOT_DIR/phase2_gapbs_direct/results/cap_sweep_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"/{baseline,farmem}

KERNEL="${KERNEL:-bfs}"                 # bfs or pr
SCALE="${SCALE:-16}"                    # fixed graph scale
CAP_MB_LIST="${CAP_MB_LIST:-16 32 64}"  # caps to sweep
REPEATS="${REPEATS:-3}"
BFS_TRIALS="${BFS_TRIALS:-2}"
PR_ITERS="${PR_ITERS:-5}"

FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}"
FM_REDIS_DIRECT_USE_FPGA="${FM_REDIS_DIRECT_USE_FPGA:-1}"
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}"
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}"
FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}"
FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}"
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$ROOT_DIR/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so}"

if [[ "$KERNEL" != "bfs" && "$KERNEL" != "pr" ]]; then
  echo "ERROR: KERNEL must be bfs or pr, got '$KERNEL'"
  exit 1
fi

"$BUILD_SCRIPT"

run_one() {
  local mode="$1"
  local cap_mb="$2"
  local rep="$3"
  local out_file="$4"
  local bin_dir="$BASE_BIN_DIR"
  if [[ "$mode" == "farmem" ]]; then
    bin_dir="$FARM_BIN_DIR"
  fi

  local cmd=("$bin_dir/$KERNEL")
  if [[ "$KERNEL" == "bfs" ]]; then
    cmd+=(-g "$SCALE" -n "$BFS_TRIALS")
  else
    cmd+=(-g "$SCALE" -i "$PR_ITERS")
  fi

  if [[ "$mode" == "baseline" ]]; then
    "${cmd[@]}" > "$out_file" 2>&1
  else
    FM_REDIS_DIRECT_ENABLE="$FM_REDIS_DIRECT_ENABLE" \
    FM_REDIS_DIRECT_USE_FPGA="$FM_REDIS_DIRECT_USE_FPGA" \
    FM_REDIS_DIRECT_MMAP_THRESHOLD="$FM_REDIS_DIRECT_MMAP_THRESHOLD" \
    FM_REDIS_DIRECT_ARENA_MB="$FM_REDIS_DIRECT_ARENA_MB" \
    FM_REDIS_DIRECT_RESIDENT_CAP_MB="$cap_mb" \
    FM_REDIS_DIRECT_RESERVE_PAGES="$FM_REDIS_DIRECT_RESERVE_PAGES" \
    FM_REDIS_DIRECT_PREFETCH_PAGES="$FM_REDIS_DIRECT_PREFETCH_PAGES" \
    FM_FP_LIB_PATH="$FM_FP_LIB_PATH" \
    "${cmd[@]}" > "$out_file" 2>&1
  fi
}

for cap_mb in $CAP_MB_LIST; do
  for rep in $(seq 1 "$REPEATS"); do
    run_one baseline "$cap_mb" "$rep" \
      "$OUT_DIR/baseline/${KERNEL}_g${SCALE}_cap${cap_mb}_r${rep}.txt"
    run_one farmem "$cap_mb" "$rep" \
      "$OUT_DIR/farmem/${KERNEL}_g${SCALE}_cap${cap_mb}_r${rep}.txt"
  done
done

python3 - "$OUT_DIR" "$KERNEL" "$SCALE" "$CAP_MB_LIST" "$REPEATS" <<'PY'
import csv
import re
import statistics
import sys
from pathlib import Path

out_dir = Path(sys.argv[1])
kernel = sys.argv[2]
scale = int(sys.argv[3])
caps = [int(x) for x in sys.argv[4].split()]
repeats = int(sys.argv[5])

time_pat = re.compile(r"^Average Time:\s*([0-9]*\.?[0-9]+)", re.MULTILINE)
stats_pat = re.compile(r"\[farmem_direct_stats\]\s+(.*)")

def parse_time(path: Path):
    txt = path.read_text(errors="replace")
    m = list(time_pat.finditer(txt))
    return float(m[-1].group(1)) if m else None

def parse_stats(path: Path):
    txt = path.read_text(errors="replace")
    out = {}
    for line in txt.splitlines():
        m = stats_pat.search(line)
        if not m:
            continue
        for tok in m.group(1).split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                out[k] = int(v)
    return out

def pct(new, old):
    if old == 0:
        return None
    return (new - old) * 100.0 / old

run_rows = []
sum_rows = []

for cap in caps:
    b_times = []
    f_times = []
    gets = []
    evs = []
    puts = []
    hfs = []

    for rep in range(1, repeats + 1):
        bfile = out_dir / "baseline" / f"{kernel}_g{scale}_cap{cap}_r{rep}.txt"
        ffile = out_dir / "farmem" / f"{kernel}_g{scale}_cap{cap}_r{rep}.txt"
        bt = parse_time(bfile)
        ft = parse_time(ffile)
        st = parse_stats(ffile)
        if bt is None or ft is None:
            raise RuntimeError(f"missing Average Time for cap={cap}, rep={rep}")
        row = {
            "kernel": kernel,
            "scale": scale,
            "cap_mb": cap,
            "repeat": rep,
            "baseline_time_s": bt,
            "farmem_time_s": ft,
            "delta_pct": pct(ft, bt),
            "faults_get": st.get("faults_get", 0),
            "evictions": st.get("evictions", 0),
            "puts": st.get("puts", 0),
            "handler_failed": st.get("handler_failed", 0),
        }
        run_rows.append(row)
        b_times.append(bt)
        f_times.append(ft)
        gets.append(row["faults_get"])
        evs.append(row["evictions"])
        puts.append(row["puts"])
        hfs.append(row["handler_failed"])

    b_med = statistics.median(b_times)
    f_med = statistics.median(f_times)
    sum_rows.append({
        "kernel": kernel,
        "scale": scale,
        "cap_mb": cap,
        "repeats": repeats,
        "baseline_time_s_median": b_med,
        "farmem_time_s_median": f_med,
        "delta_pct_median": pct(f_med, b_med),
        "faults_get_median": int(statistics.median(gets)),
        "evictions_median": int(statistics.median(evs)),
        "puts_median": int(statistics.median(puts)),
        "handler_failed_max": max(hfs),
    })

runs_csv = out_dir / "runs.csv"
summary_csv = out_dir / "summary.csv"
summary_md = out_dir / "summary.md"

with runs_csv.open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow([
        "kernel", "scale", "cap_mb", "repeat", "baseline_time_s", "farmem_time_s",
        "delta_pct", "faults_get", "evictions", "puts", "handler_failed"
    ])
    for r in run_rows:
        w.writerow([
            r["kernel"], r["scale"], r["cap_mb"], r["repeat"],
            f"{r['baseline_time_s']:.6f}", f"{r['farmem_time_s']:.6f}",
            f"{r['delta_pct']:+.3f}" if r["delta_pct"] is not None else "",
            r["faults_get"], r["evictions"], r["puts"], r["handler_failed"]
        ])

with summary_csv.open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow([
        "kernel", "scale", "cap_mb", "repeats", "baseline_time_s_median",
        "farmem_time_s_median", "delta_pct_median", "faults_get_median",
        "evictions_median", "puts_median", "handler_failed_max"
    ])
    for r in sum_rows:
        w.writerow([
            r["kernel"], r["scale"], r["cap_mb"], r["repeats"],
            f"{r['baseline_time_s_median']:.6f}", f"{r['farmem_time_s_median']:.6f}",
            f"{r['delta_pct_median']:+.3f}" if r["delta_pct_median"] is not None else "",
            r["faults_get_median"], r["evictions_median"], r["puts_median"], r["handler_failed_max"]
        ])

lines = []
lines.append(f"# GAPBS Cap Sweep ({kernel.upper()}, g{scale})")
lines.append("")
lines.append("| cap (MB) | repeats | baseline median time (s) | farmem median time (s) | delta median % | faults_get median | evictions median | puts median | handler_failed max |")
lines.append("|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
for r in sum_rows:
    lines.append(
        f"| {r['cap_mb']} | {r['repeats']} | {r['baseline_time_s_median']:.6f} | "
        f"{r['farmem_time_s_median']:.6f} | {r['delta_pct_median']:+.3f} | "
        f"{r['faults_get_median']} | {r['evictions_median']} | {r['puts_median']} | {r['handler_failed_max']} |"
    )
summary_md.write_text("\n".join(lines) + "\n", encoding="utf-8")

print(f"runs_csv={runs_csv}")
print(f"summary_csv={summary_csv}")
print(f"summary_md={summary_md}")
PY

echo "results_dir=$OUT_DIR"
