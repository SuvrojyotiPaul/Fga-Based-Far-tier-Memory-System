#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT_SAFE="/tmp/memory_project"
WORK_DIR="$ROOT_DIR/phase2_memcached_direct"
OUT_DIR="${1:-$WORK_DIR/results/memcached_direct_compare_$(date +%Y%m%d_%H%M%S)}"
if [[ "$OUT_DIR" != /* ]]; then
  OUT_DIR="$ROOT_DIR/$OUT_DIR"
fi
mkdir -p "$OUT_DIR"/{baseline,farmem}
ln -sfn "$ROOT_DIR" "$ROOT_SAFE"

BASE_BIN="${BASE_BIN:-$WORK_DIR/bin/memcached-baseline}"
FARM_BIN="${FARM_BIN:-$WORK_DIR/bin/memcached-farmem}"
MEMTIER_BIN="${MEMTIER_BIN:-memtier_benchmark}"

if [[ ! -x "$BASE_BIN" || ! -x "$FARM_BIN" ]]; then
  "$WORK_DIR/scripts/build_memcached_direct.sh"
fi

if ! command -v "$MEMTIER_BIN" >/dev/null 2>&1; then
  echo "ERROR: memtier_benchmark not found in PATH"
  exit 1
fi

PORT_BASELINE="${PORT_BASELINE:-11231}"
PORT_FARMEM="${PORT_FARMEM:-11232}"
MEMCACHED_MEM_MB="${MEMCACHED_MEM_MB:-256}"
DATA_SIZE="${DATA_SIZE:-1024}"
KEY_MIN="${KEY_MIN:-1}"
KEY_MAX="${KEY_MAX:-10000}"
LOAD_REQUESTS="${LOAD_REQUESTS:-10000}"
RUN_TIME_S="${RUN_TIME_S:-10}"
LOAD_TIMEOUT_S="${LOAD_TIMEOUT_S:-180}"
RUN_TIMEOUT_S="${RUN_TIMEOUT_S:-180}"
RUN_THREADS="${RUN_THREADS:-1}"
RUN_CLIENTS="${RUN_CLIENTS:-1}"
RUN_PIPELINE="${RUN_PIPELINE:-1}"
RUN_RATIO="${RUN_RATIO:-1:10}"
RUN_KEY_PATTERN="${RUN_KEY_PATTERN:-R:R}"
RUN_KEY_ZIPF_EXP="${RUN_KEY_ZIPF_EXP:-}"
RUN_KEY_STDDEV="${RUN_KEY_STDDEV:-}"
RUN_KEY_MEDIAN="${RUN_KEY_MEDIAN:-}"
RUN_RECONNECT_ON_ERROR="${RUN_RECONNECT_ON_ERROR:-1}"
RUN_MAX_RECONNECT_ATTEMPTS="${RUN_MAX_RECONNECT_ATTEMPTS:-100}"
RUN_RECONNECT_BACKOFF_FACTOR="${RUN_RECONNECT_BACKOFF_FACTOR:-0}"
MEMCACHED_VERBOSE="${MEMCACHED_VERBOSE:-0}"

FP_API_DIR="$ROOT_SAFE/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API"
FARM_LIB_DIR="$ROOT_SAFE/phase2_torchrec_direct/build"

cleanup() {
  if [[ -n "${BASE_PID:-}" ]]; then
    kill -9 "$BASE_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "${FARM_PID:-}" ]]; then
    kill -9 "$FARM_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

run_load_and_run() {
  local port="$1"
  local out_subdir="$2"

  timeout "$LOAD_TIMEOUT_S" "$MEMTIER_BIN" -s 127.0.0.1 -p "$port" -P memcache_text \
    --ratio=1:0 --data-size="$DATA_SIZE" \
    --key-minimum="$KEY_MIN" --key-maximum="$KEY_MAX" \
    --key-pattern=S:S --requests="$LOAD_REQUESTS" \
    --threads=1 --clients=1 --pipeline=1 \
    --hide-histogram \
    --json-out-file "$out_subdir/load.json" \
    > "$out_subdir/load.txt" 2>&1

  local run_cmd=(
    timeout "$RUN_TIMEOUT_S" "$MEMTIER_BIN" -s 127.0.0.1 -p "$port" -P memcache_text
    --ratio="$RUN_RATIO" --data-size="$DATA_SIZE"
    --key-minimum="$KEY_MIN" --key-maximum="$KEY_MAX"
    --key-pattern="$RUN_KEY_PATTERN"
    --threads="$RUN_THREADS" --clients="$RUN_CLIENTS" --pipeline="$RUN_PIPELINE"
    --test-time="$RUN_TIME_S"
    --hide-histogram
    --json-out-file "$out_subdir/run.json"
  )
  if [[ -n "$RUN_KEY_ZIPF_EXP" ]]; then
    run_cmd+=(--key-zipf-exp="$RUN_KEY_ZIPF_EXP")
  fi
  if [[ -n "$RUN_KEY_STDDEV" ]]; then
    run_cmd+=(--key-stddev="$RUN_KEY_STDDEV")
  fi
  if [[ -n "$RUN_KEY_MEDIAN" ]]; then
    run_cmd+=(--key-median="$RUN_KEY_MEDIAN")
  fi
  if [[ "$RUN_RECONNECT_ON_ERROR" == "1" ]]; then
    run_cmd+=(--reconnect-on-error)
    run_cmd+=(--max-reconnect-attempts="$RUN_MAX_RECONNECT_ATTEMPTS")
    if [[ "$RUN_RECONNECT_BACKOFF_FACTOR" -gt 0 ]]; then
      run_cmd+=(--reconnect-backoff-factor="$RUN_RECONNECT_BACKOFF_FACTOR")
    fi
  fi
  "${run_cmd[@]}" > "$out_subdir/run.txt" 2>&1
}

echo "[1/4] baseline memcached start"
base_verbose=()
if [[ "$MEMCACHED_VERBOSE" -ge 1 ]]; then
  base_verbose+=("-v")
fi
if [[ "$MEMCACHED_VERBOSE" -ge 2 ]]; then
  base_verbose+=("-v")
fi
"$BASE_BIN" -p "$PORT_BASELINE" -U 0 -m "$MEMCACHED_MEM_MB" "${base_verbose[@]}" \
  > "$OUT_DIR/baseline/memcached.log" 2>&1 &
BASE_PID=$!
sleep 1

echo "[2/4] baseline memtier load+run"
run_load_and_run "$PORT_BASELINE" "$OUT_DIR/baseline"
kill -TERM "$BASE_PID" >/dev/null 2>&1 || true
wait "$BASE_PID" >/dev/null 2>&1 || true
unset BASE_PID

echo "[3/4] farmem-direct memcached start"
farm_verbose=()
if [[ "$MEMCACHED_VERBOSE" -ge 1 ]]; then
  farm_verbose+=("-v")
fi
if [[ "$MEMCACHED_VERBOSE" -ge 2 ]]; then
  farm_verbose+=("-v")
fi
FM_MEMCACHED_DIRECT_ENABLE="${FM_MEMCACHED_DIRECT_ENABLE:-1}" \
FM_REDIS_DIRECT_ENABLE="${FM_REDIS_DIRECT_ENABLE:-1}" \
FM_REDIS_DIRECT_USE_FPGA="${FM_REDIS_DIRECT_USE_FPGA:-1}" \
FM_REDIS_DIRECT_MMAP_THRESHOLD="${FM_REDIS_DIRECT_MMAP_THRESHOLD:-768}" \
FM_REDIS_DIRECT_ARENA_MB="${FM_REDIS_DIRECT_ARENA_MB:-512}" \
FM_REDIS_DIRECT_RESIDENT_CAP_MB="${FM_REDIS_DIRECT_RESIDENT_CAP_MB:-16}" \
FM_REDIS_DIRECT_RESERVE_PAGES="${FM_REDIS_DIRECT_RESERVE_PAGES:-32}" \
FM_REDIS_DIRECT_PREFETCH_PAGES="${FM_REDIS_DIRECT_PREFETCH_PAGES:-0}" \
FM_FP_LIB_PATH="${FM_FP_LIB_PATH:-$FP_API_DIR/libokFrontPanel.so}" \
LD_LIBRARY_PATH="$FP_API_DIR:$FARM_LIB_DIR:${LD_LIBRARY_PATH:-}" \
"$FARM_BIN" -p "$PORT_FARMEM" -U 0 -m "$MEMCACHED_MEM_MB" "${farm_verbose[@]}" \
  > "$OUT_DIR/farmem/memcached.log" 2>&1 &
FARM_PID=$!
sleep 1

echo "[4/4] farmem memtier load+run"
run_load_and_run "$PORT_FARMEM" "$OUT_DIR/farmem"
kill -TERM "$FARM_PID" >/dev/null 2>&1 || true
wait "$FARM_PID" >/dev/null 2>&1 || true
unset FARM_PID

python3 - "$OUT_DIR" <<'PY'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])

def load_json(path: Path):
    return json.loads(path.read_text())

def totals(path: Path):
    j = load_json(path)
    t = j["ALL STATS"]["Totals"]
    p = t.get("Percentile Latencies", {})
    return {
        "ops_sec": float(t.get("Ops/sec", 0.0)),
        "p50_ms": float(p.get("p50.00", 0.0)),
        "p99_ms": float(p.get("p99.00", 0.0)),
        "p999_ms": float(p.get("p99.90", 0.0)),
    }

def parse_farmem_stats(log_path: Path):
    out = {}
    pat = re.compile(r"\[farmem_direct_stats\]\s+(.*)")
    if not log_path.exists():
        return out
    for line in log_path.read_text().splitlines():
        m = pat.search(line)
        if not m:
            continue
        for tok in m.group(1).split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                out[k] = v
    return out

base_run = totals(root / "baseline" / "run.json")
farm_run = totals(root / "farmem" / "run.json")
farm_stats = parse_farmem_stats(root / "farmem" / "memcached.log")

def pct(new, old):
    return 0.0 if old == 0 else (new - old) * 100.0 / old

summary = {
    "baseline_ops_sec": base_run["ops_sec"],
    "farmem_ops_sec": farm_run["ops_sec"],
    "ops_delta_pct": pct(farm_run["ops_sec"], base_run["ops_sec"]),
    "baseline_p99_ms": base_run["p99_ms"],
    "farmem_p99_ms": farm_run["p99_ms"],
    "p99_delta_pct": pct(farm_run["p99_ms"], base_run["p99_ms"]),
    "farmem_faults_total": int(farm_stats.get("faults_total", "0")),
    "farmem_faults_get": int(farm_stats.get("faults_get", "0")),
    "farmem_faults_zero": int(farm_stats.get("faults_zero", "0")),
    "farmem_faults_wp": int(farm_stats.get("faults_wp", "0")),
    "farmem_evictions": int(farm_stats.get("evictions", "0")),
    "farmem_puts": int(farm_stats.get("puts", "0")),
}

(root / "summary.json").write_text(json.dumps(summary, indent=2))

lines = []
lines.append("# Memcached Direct Integration: Baseline vs Farmem")
lines.append("")
lines.append("## Throughput/Latency")
lines.append(f"- baseline ops/sec: `{summary['baseline_ops_sec']:.2f}`")
lines.append(f"- farmem ops/sec: `{summary['farmem_ops_sec']:.2f}`")
lines.append(f"- ops delta: `{summary['ops_delta_pct']:+.3f}%`")
lines.append(f"- baseline p99 latency (ms): `{summary['baseline_p99_ms']:.3f}`")
lines.append(f"- farmem p99 latency (ms): `{summary['farmem_p99_ms']:.3f}`")
lines.append(f"- p99 delta: `{summary['p99_delta_pct']:+.3f}%`")
lines.append("")
lines.append("## Farmem Counters")
lines.append(f"- faults_total: `{summary['farmem_faults_total']}`")
lines.append(f"- faults_get: `{summary['farmem_faults_get']}`")
lines.append(f"- faults_zero: `{summary['farmem_faults_zero']}`")
lines.append(f"- faults_wp: `{summary['farmem_faults_wp']}`")
lines.append(f"- evictions: `{summary['farmem_evictions']}`")
lines.append(f"- puts: `{summary['farmem_puts']}`")
lines.append("")
lines.append("## Files")
lines.append("- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`")
lines.append("- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`")

(root / "summary.md").write_text("\n".join(lines) + "\n")
print(f"summary_json={root / 'summary.json'}")
print(f"summary_md={root / 'summary.md'}")
PY

echo "results_dir=$OUT_DIR"
