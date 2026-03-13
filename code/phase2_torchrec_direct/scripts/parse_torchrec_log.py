#!/usr/bin/env python3
import argparse
import json
import re
from pathlib import Path

CASE_RE = re.compile(
    r"EBC num_tables = (?P<num_tables>\d+), num_embeddings = (?P<num_embeddings>\d+), embedding_dim = (?P<embedding_dim>\d+):"
)
TIME_RE = re.compile(
    r"ebc_time = (?P<ebc>[0-9.]+) sec, fused_ebc_time = (?P<fused>[0-9.]+) sec, speedup = (?P<speedup>[0-9.]+)"
)
STATS_RE = re.compile(r"\[farmem_direct_stats\]\s+(?P<body>.*)$")


def parse_stats_blob(blob: str):
    out = {}
    for token in blob.split():
        if "=" not in token:
            continue
        k, v = token.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def parse_log(path: Path):
    lines = path.read_text(errors="ignore").splitlines()
    cases = []
    pending = None
    last_stats = {}
    moved_weight_events = 0

    for raw in lines:
        if "farmem_direct moved_weights=" in raw:
            moved_weight_events += 1

        mc = CASE_RE.search(raw)
        if mc:
            pending = {
                "num_tables": int(mc.group("num_tables")),
                "num_embeddings": int(mc.group("num_embeddings")),
                "embedding_dim": int(mc.group("embedding_dim")),
            }
            continue

        mt = TIME_RE.search(raw)
        if mt and pending is not None:
            pending["ebc_time_s"] = float(mt.group("ebc"))
            pending["fused_time_s"] = float(mt.group("fused"))
            pending["speedup"] = float(mt.group("speedup"))
            cases.append(pending)
            pending = None
            continue

        ms = STATS_RE.search(raw)
        if ms:
            last_stats = parse_stats_blob(ms.group("body"))

    out = {
        "cases_count": len(cases),
        "moved_weight_events": moved_weight_events,
        "mean_ebc_time_s": 0.0,
        "mean_fused_time_s": 0.0,
        "first_ebc_time_s": 0.0,
        "first_fused_time_s": 0.0,
        "last_ebc_time_s": 0.0,
        "last_fused_time_s": 0.0,
    }
    if cases:
        out["mean_ebc_time_s"] = sum(c["ebc_time_s"] for c in cases) / len(cases)
        out["mean_fused_time_s"] = sum(c["fused_time_s"] for c in cases) / len(cases)
        out["first_ebc_time_s"] = cases[0]["ebc_time_s"]
        out["first_fused_time_s"] = cases[0]["fused_time_s"]
        out["last_ebc_time_s"] = cases[-1]["ebc_time_s"]
        out["last_fused_time_s"] = cases[-1]["fused_time_s"]

    for k, v in last_stats.items():
        out[f"farmem_{k}"] = v

    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", required=True, help="log file path")
    ap.add_argument("--key", default="", help="single key to print")
    args = ap.parse_args()

    metrics = parse_log(Path(args.file))
    if args.key:
        print(metrics.get(args.key, ""))
    else:
        print(json.dumps(metrics, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
