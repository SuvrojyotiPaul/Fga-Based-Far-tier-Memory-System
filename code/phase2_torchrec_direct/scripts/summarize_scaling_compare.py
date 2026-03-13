#!/usr/bin/env python3
import csv
import re
import sys
from pathlib import Path


CASE_RE = re.compile(
    r"EBC num_tables = (?P<num_tables>\d+), num_embeddings = (?P<num_embeddings>\d+), embedding_dim = (?P<embedding_dim>\d+):"
)
TIME_RE = re.compile(
    r"ebc_time = (?P<ebc>[0-9.]+) sec, fused_ebc_time = (?P<fused>[0-9.]+) sec, speedup = (?P<speedup>[0-9.]+)"
)


def parse_file(path: Path):
    out = {}
    pending = None
    for raw in path.read_text(errors="ignore").splitlines():
        m_case = CASE_RE.search(raw)
        if m_case:
            pending = (
                int(m_case.group("num_tables")),
                int(m_case.group("num_embeddings")),
                int(m_case.group("embedding_dim")),
            )
            continue
        m_time = TIME_RE.search(raw)
        if m_time and pending is not None:
            out[pending] = {
                "ebc_time_s": float(m_time.group("ebc")),
                "fused_time_s": float(m_time.group("fused")),
                "speedup": float(m_time.group("speedup")),
            }
            pending = None
    return out


def pct_delta(new: float, old: float) -> float:
    if old == 0.0:
        return 0.0
    return (new - old) * 100.0 / old


def main():
    if len(sys.argv) != 4:
        print("usage: summarize_scaling_compare.py <baseline_txt> <farmem_txt> <out_csv>")
        sys.exit(1)

    base_path = Path(sys.argv[1])
    farm_path = Path(sys.argv[2])
    out_csv = Path(sys.argv[3])

    base = parse_file(base_path)
    farm = parse_file(farm_path)

    keys = sorted(set(base.keys()) & set(farm.keys()))
    out_csv.parent.mkdir(parents=True, exist_ok=True)

    with out_csv.open("w", newline="") as f:
        w = csv.writer(f)
        w.writerow(
            [
                "num_tables",
                "num_embeddings",
                "embedding_dim",
                "baseline_ebc_time_s",
                "farmem_ebc_time_s",
                "ebc_delta_pct",
                "baseline_fused_time_s",
                "farmem_fused_time_s",
                "fused_delta_pct",
            ]
        )
        for k in keys:
            b = base[k]
            r = farm[k]
            w.writerow(
                [
                    k[0],
                    k[1],
                    k[2],
                    f"{b['ebc_time_s']:.9f}",
                    f"{r['ebc_time_s']:.9f}",
                    f"{pct_delta(r['ebc_time_s'], b['ebc_time_s']):.3f}",
                    f"{b['fused_time_s']:.9f}",
                    f"{r['fused_time_s']:.9f}",
                    f"{pct_delta(r['fused_time_s'], b['fused_time_s']):.3f}",
                ]
            )

    if not keys:
        print("matched_cases=0")
        return

    fused_deltas = [pct_delta(farm[k]["fused_time_s"], base[k]["fused_time_s"]) for k in keys]
    ebc_deltas = [pct_delta(farm[k]["ebc_time_s"], base[k]["ebc_time_s"]) for k in keys]
    better_fused = sum(1 for x in fused_deltas if x < 0)
    better_ebc = sum(1 for x in ebc_deltas if x < 0)

    print(f"matched_cases={len(keys)}")
    print(f"fused_avg_delta_pct={sum(fused_deltas)/len(fused_deltas):.3f}")
    print(f"ebc_avg_delta_pct={sum(ebc_deltas)/len(ebc_deltas):.3f}")
    print(f"fused_better_cases={better_fused}/{len(keys)}")
    print(f"ebc_better_cases={better_ebc}/{len(keys)}")


if __name__ == "__main__":
    main()
