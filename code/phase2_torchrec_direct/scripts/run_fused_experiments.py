#!/usr/bin/env python3
import argparse
import csv
import json
import os
import re
import statistics
import subprocess
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Dict, List, Optional, Tuple


SCRIPT_DIR = Path(__file__).resolve().parent
ROOT_DIR = SCRIPT_DIR.parent.parent
PROBE = ROOT_DIR / "phase2_torchrec_direct" / "scripts" / "probe_fused_mincore.py"


@dataclass
class ProbeCfg:
    num_tables: int = 10
    embedding_dim: int = 64
    batch_size: int = 64
    num_batches: int = 8
    epochs: int = 2
    hotset_fraction: float = 1.0


def _parse_last_json(stdout_text: str) -> Dict:
    lines = stdout_text.splitlines()
    for line in reversed(lines):
        line = line.strip()
        if line.startswith("{") and line.endswith("}"):
            return json.loads(line)
    raise RuntimeError("No JSON payload found in probe stdout")


def _parse_farmem_stats(stderr_text: str) -> Dict[str, str]:
    out: Dict[str, str] = {}
    m = re.search(r"\[farmem_direct_stats\]\s+(.*)", stderr_text)
    if not m:
        return out
    for tok in m.group(1).split():
        if "=" not in tok:
            continue
        k, v = tok.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def _run_probe(
    out_dir: Path,
    tag: str,
    num_embeddings: int,
    cfg: ProbeCfg,
    farmem: bool,
    cap_mb: int,
    repeat_idx: Optional[int] = None,
) -> Tuple[Dict, Dict[str, str]]:
    tag_with_repeat = f"{tag}_r{repeat_idx}" if repeat_idx is not None else tag
    stdout_path = out_dir / "raw" / f"{tag_with_repeat}.stdout"
    stderr_path = out_dir / "raw" / f"{tag_with_repeat}.stderr"

    venv_python = ROOT_DIR / ".venvs" / "torchrec" / "bin" / "python"
    python_bin = os.environ.get("PYTHON", "")
    if not python_bin:
        python_bin = str(venv_python if venv_python.exists() else "python")

    cmd = [
        python_bin,
        str(PROBE),
        "--num-tables",
        str(cfg.num_tables),
        "--num-embeddings",
        str(num_embeddings),
        "--embedding-dim",
        str(cfg.embedding_dim),
        "--batch-size",
        str(cfg.batch_size),
        "--num-batches",
        str(cfg.num_batches),
        "--epochs",
        str(cfg.epochs),
        "--hotset-fraction",
        str(cfg.hotset_fraction),
    ]
    if farmem:
        cmd.append("--farmem-direct")

    env = os.environ.copy()
    env.setdefault("FM_TORCHREC_DIRECT_LIB_PATH", str(ROOT_DIR / "phase2_torchrec_direct" / "build" / "libfarmem_alloc_direct.so"))
    if farmem:
        env["FM_REDIS_DIRECT_ENABLE"] = "1"
        env["FM_REDIS_DIRECT_USE_FPGA"] = env.get("FM_REDIS_DIRECT_USE_FPGA", "1")
        env["FM_REDIS_DIRECT_MMAP_THRESHOLD"] = env.get("FM_REDIS_DIRECT_MMAP_THRESHOLD", "768")
        env["FM_REDIS_DIRECT_ARENA_MB"] = env.get("FM_REDIS_DIRECT_ARENA_MB", "512")
        env["FM_REDIS_DIRECT_RESIDENT_CAP_MB"] = str(cap_mb)
        env["FM_REDIS_DIRECT_RESERVE_PAGES"] = env.get("FM_REDIS_DIRECT_RESERVE_PAGES", "32")
        env["FM_REDIS_DIRECT_PREFETCH_PAGES"] = env.get("FM_REDIS_DIRECT_PREFETCH_PAGES", "0")
        env.setdefault(
            "FM_FP_LIB_PATH",
            str(ROOT_DIR / "FrontPanel-Ubuntu24.04LTS-x64-5.3.6" / "API" / "libokFrontPanel.so"),
        )
        fp_dir = str(ROOT_DIR / "FrontPanel-Ubuntu24.04LTS-x64-5.3.6" / "API")
        env["LD_LIBRARY_PATH"] = fp_dir + ":" + env.get("LD_LIBRARY_PATH", "")

    if repeat_idx is None:
        repeat_txt = ""
    else:
        repeat_txt = f" repeat={repeat_idx}"
    print(
        f"[run] {tag}: {'farmem' if farmem else 'baseline'} num_embeddings={num_embeddings} cap={cap_mb}MB{repeat_txt}"
    )
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True, check=True)
    stdout_path.write_text(proc.stdout)
    stderr_path.write_text(proc.stderr)

    res = _parse_last_json(proc.stdout)
    stats = _parse_farmem_stats(proc.stderr)
    return res, stats


def _row(
    scenario: str,
    num_embeddings: int,
    cap_mb: int,
    baseline_runs: List[Dict],
    farmem_runs: List[Dict],
    farmem_stats_runs: List[Dict[str, str]],
) -> Dict:
    b_times = [float(x["fused_time_avg_s"]) for x in baseline_runs]
    f_times = [float(x["fused_time_avg_s"]) for x in farmem_runs]
    b_t = statistics.median(b_times)
    f_t = statistics.median(f_times)
    delta = 0.0 if b_t == 0 else (f_t - b_t) * 100.0 / b_t

    b_pages = [int(x["pages_resident"]) for x in baseline_runs]
    f_pages = [int(x["pages_resident"]) for x in farmem_runs]
    b_res_mib = [float(x["resident_mib"]) for x in baseline_runs]
    f_res_mib = [float(x["resident_mib"]) for x in farmem_runs]
    f_res_frac = [float(x["resident_fraction"]) for x in farmem_runs]

    def _med_stat(name: str) -> str:
        vals: List[float] = []
        for st in farmem_stats_runs:
            v = st.get(name, "")
            if v == "":
                continue
            try:
                vals.append(float(v))
            except ValueError:
                continue
        if not vals:
            return ""
        return str(int(round(statistics.median(vals))))

    workload_mib = float(baseline_runs[0]["bytes_total_weights"]) / (1024 * 1024)
    return {
        "scenario": scenario,
        "num_embeddings": num_embeddings,
        "workload_mib": f"{workload_mib:.2f}",
        "cap_mb": cap_mb,
        "repeats": len(baseline_runs),
        "baseline_time_s": f"{b_t:.9f}",
        "farmem_time_s": f"{f_t:.9f}",
        "delta_pct": f"{delta:.3f}",
        "baseline_resident_pages": int(statistics.median(b_pages)),
        "farmem_resident_pages": int(statistics.median(f_pages)),
        "baseline_resident_mib": f"{statistics.median(b_res_mib):.3f}",
        "farmem_resident_mib": f"{statistics.median(f_res_mib):.3f}",
        "farmem_resident_fraction": f"{statistics.median(f_res_frac):.6f}",
        "farmem_faults_total": _med_stat("faults_total"),
        "farmem_faults_get": _med_stat("faults_get"),
        "farmem_faults_zero": _med_stat("faults_zero"),
        "farmem_evictions": _med_stat("evictions"),
        "farmem_puts": _med_stat("puts"),
        "farmem_bytes_put": _med_stat("bytes_put"),
        "baseline_time_samples_s": ";".join(f"{x:.9f}" for x in b_times),
        "farmem_time_samples_s": ";".join(f"{x:.9f}" for x in f_times),
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", default="", help="optional explicit output directory")
    ap.add_argument("--repeats", type=int, default=1, help="number of repeats per point (median is reported)")
    ap.add_argument("--only-test1", action="store_true", help="run only Test 1 (scale with cap=16MB)")
    args = ap.parse_args()
    repeats = max(1, args.repeats)

    out_dir = Path(args.out_dir) if args.out_dir else (
        ROOT_DIR
        / "phase2_torchrec_direct"
        / "results"
        / f"fused_scale_cap_sweep_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
    )
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "raw").mkdir(parents=True, exist_ok=True)

    cfg = ProbeCfg()
    emb_80 = 32768
    emb_160 = 65536
    emb_320 = 131072

    # Baselines (repeated per workload size).
    base_80_runs: List[Dict] = []
    base_160_runs: List[Dict] = []
    base_320_runs: List[Dict] = []
    for r in range(1, repeats + 1):
        b80, _ = _run_probe(out_dir, "baseline_80mb", emb_80, cfg, farmem=False, cap_mb=0, repeat_idx=r)
        b160, _ = _run_probe(out_dir, "baseline_160mb", emb_160, cfg, farmem=False, cap_mb=0, repeat_idx=r)
        b320, _ = _run_probe(out_dir, "baseline_320mb", emb_320, cfg, farmem=False, cap_mb=0, repeat_idx=r)
        base_80_runs.append(b80)
        base_160_runs.append(b160)
        base_320_runs.append(b320)

    rows: List[Dict] = []

    # 1) Scale workload with fixed 16MB cap.
    for num_embeddings, baseline_runs, label in [
        (emb_80, base_80_runs, "scale_cap16"),
        (emb_160, base_160_runs, "scale_cap16"),
        (emb_320, base_320_runs, "scale_cap16"),
    ]:
        farmem_runs: List[Dict] = []
        farmem_stats_runs: List[Dict[str, str]] = []
        for r in range(1, repeats + 1):
            f_res, f_stats = _run_probe(
                out_dir,
                f"farmem_cap16_emb{num_embeddings}",
                num_embeddings,
                cfg,
                farmem=True,
                cap_mb=16,
                repeat_idx=r,
            )
            farmem_runs.append(f_res)
            farmem_stats_runs.append(f_stats)
        rows.append(_row(label, num_embeddings, 16, baseline_runs, farmem_runs, farmem_stats_runs))

    # 2) Sweep cap for 80MB workload.
    if not args.only_test1:
        for cap in [16, 32, 64]:
            farmem_runs = []
            farmem_stats_runs = []
            for r in range(1, repeats + 1):
                f_res, f_stats = _run_probe(
                    out_dir,
                    f"farmem_cap{cap}_emb{emb_80}",
                    emb_80,
                    cfg,
                    farmem=True,
                    cap_mb=cap,
                    repeat_idx=r,
                )
                farmem_runs.append(f_res)
                farmem_stats_runs.append(f_stats)
            rows.append(_row("cap_sweep_80mb", emb_80, cap, base_80_runs, farmem_runs, farmem_stats_runs))

    csv_path = out_dir / "results.csv"
    fields = [
        "scenario",
        "num_embeddings",
        "workload_mib",
        "cap_mb",
        "repeats",
        "baseline_time_s",
        "farmem_time_s",
        "delta_pct",
        "baseline_resident_pages",
        "farmem_resident_pages",
        "baseline_resident_mib",
        "farmem_resident_mib",
        "farmem_resident_fraction",
        "farmem_faults_total",
        "farmem_faults_get",
        "farmem_faults_zero",
        "farmem_evictions",
        "farmem_puts",
        "farmem_bytes_put",
        "baseline_time_samples_s",
        "farmem_time_samples_s",
    ]
    with csv_path.open("w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)

    md = out_dir / "summary.md"
    lines: List[str] = []
    lines.append("# Fused Workload Scaling + Cap Sweep")
    lines.append("")
    lines.append("## Requested studies")
    lines.append("- Scale fused workload with fixed cap=16MB: 80MB, 160MB, 320MB")
    if not args.only_test1:
        lines.append("- Sweep cap on 80MB fused workload: 16MB, 32MB, 64MB")
    lines.append(f"- Repeats per point: {repeats} (median values reported)")
    lines.append("")
    lines.append("## Result file")
    lines.append(f"- `{csv_path}`")
    lines.append("")
    lines.append("## Scale with cap=16MB")
    for r in rows:
        if r["scenario"] != "scale_cap16":
            continue
        lines.append(
            f"- workload={r['workload_mib']}MB cap={r['cap_mb']}MB "
            f"delta={r['delta_pct']}% baseline_res={r['baseline_resident_mib']}MB "
            f"farmem_res={r['farmem_resident_mib']}MB evictions={r['farmem_evictions']}"
        )
    if not args.only_test1:
        lines.append("")
        lines.append("## Cap sweep at 80MB")
        for r in rows:
            if r["scenario"] != "cap_sweep_80mb":
                continue
            lines.append(
                f"- cap={r['cap_mb']}MB delta={r['delta_pct']}% "
                f"farmem_res={r['farmem_resident_mib']}MB evictions={r['farmem_evictions']}"
            )

    md.write_text("\n".join(lines) + "\n")

    print(f"results_dir={out_dir}")
    print(f"results_csv={csv_path}")
    print(f"summary={md}")


if __name__ == "__main__":
    main()
