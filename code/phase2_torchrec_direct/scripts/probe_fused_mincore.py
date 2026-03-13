#!/usr/bin/env python3
import argparse
import ctypes
import json
import os
import sys
from pathlib import Path
from dataclasses import asdict, dataclass

import torch
from torchrec.modules.embedding_configs import EmbeddingBagConfig
from torchrec.modules.fused_embedding_modules import FusedEmbeddingBagCollection

SCRIPT_DIR = Path(__file__).resolve().parent
ROOT_DIR = SCRIPT_DIR.parent.parent
BENCH_DIR = ROOT_DIR / "torchrec" / "benchmarks"
if str(BENCH_DIR) not in sys.path:
    sys.path.insert(0, str(BENCH_DIR))

import ebc_benchmarks_utils


@dataclass
class ProbeResult:
    mode: str
    num_tables: int
    num_embeddings: int
    embedding_dim: int
    bytes_total_weights: int
    pages_total_weights_raw: int
    pages_total_mincore_ranges: int
    pages_resident: int
    resident_mib: float
    total_mapped_mib: float
    resident_fraction: float
    fused_time_avg_s: float
    fused_time_std_s: float
    farmem_stats_reset_rc: int = -1
    train_faults_total: int = -1
    train_faults_get: int = -1
    train_faults_zero: int = -1
    train_faults_wp: int = -1
    train_evictions: int = -1
    train_puts: int = -1
    train_bytes_get: int = -1
    train_bytes_put: int = -1


def mincore_pages(addr: int, nbytes: int):
    page_size = os.sysconf("SC_PAGE_SIZE")
    aligned_start = addr & ~(page_size - 1)
    end = addr + nbytes
    aligned_end = (end + page_size - 1) & ~(page_size - 1)
    aligned_len = aligned_end - aligned_start
    vec_len = aligned_len // page_size

    libc = ctypes.CDLL("libc.so.6", use_errno=True)
    vec = (ctypes.c_ubyte * vec_len)()
    rc = libc.mincore(ctypes.c_void_p(aligned_start), ctypes.c_size_t(aligned_len), vec)
    if rc != 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))
    resident = sum(1 for v in vec if (v & 1) != 0)
    return resident, vec_len


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--farmem-direct", action="store_true")
    ap.add_argument("--farmem-lib-path", default=os.environ.get(
        "FM_TORCHREC_DIRECT_LIB_PATH",
        "/home/paul/Memory project/phase2_torchrec_direct/build/libfarmem_alloc_direct.so",
    ))
    ap.add_argument("--num-tables", type=int, default=10)
    ap.add_argument("--num-embeddings", type=int, default=32768)
    ap.add_argument("--embedding-dim", type=int, default=64)
    ap.add_argument("--batch-size", type=int, default=64)
    ap.add_argument("--num-batches", type=int, default=8)
    ap.add_argument("--epochs", type=int, default=2)
    ap.add_argument("--hotset-fraction", type=float, default=1.0)
    args = ap.parse_args()

    cfgs = [
        EmbeddingBagConfig(
            name=f"ebc_{i}",
            embedding_dim=args.embedding_dim,
            num_embeddings=args.num_embeddings,
            feature_names=[f"ebc_{i}_feat_1"],
        )
        for i in range(args.num_tables)
    ]

    model = FusedEmbeddingBagCollection(
        tables=cfgs,
        optimizer_type=torch.optim.SGD,
        optimizer_kwargs={"lr": 0.02},
        device=torch.device("cpu"),
    )

    stats_reset_rc = -1
    train_stats = {}
    if args.farmem_direct:
        from farmem_direct_allocator import get_farmem_stats, move_embedding_weights_to_farmem, reset_farmem_stats
        moved = move_embedding_weights_to_farmem(model, args.farmem_lib_path)
        print(f"moved_weights={moved}")
        # Exclude one-time model move/setup from training-phase stats.
        stats_reset_rc = reset_farmem_stats(args.farmem_lib_path)

    dataset = ebc_benchmarks_utils.get_random_dataset(
        batch_size=args.batch_size,
        num_batches=args.num_batches,
        num_dense_features=1024,
        embedding_bag_configs=cfgs,
        hotset_fraction=args.hotset_fraction,
    )

    # Touch/update weights before probing residency.
    avg, std = ebc_benchmarks_utils.train(
        model=model,
        optimizer=None,
        dataset=dataset,
        device=torch.device("cpu"),
        epochs=args.epochs,
    )
    if args.farmem_direct:
        train_stats = get_farmem_stats(args.farmem_lib_path)

    weight_params = [p for n, p in model.named_parameters() if n.endswith(".weight")]
    bytes_total = sum(int(p.numel() * p.element_size()) for p in weight_params)
    raw_pages = bytes_total // 4096

    resident_pages = 0
    total_pages = 0
    for p in weight_params:
        addr = int(p.data_ptr())
        nbytes = int(p.numel() * p.element_size())
        r, t = mincore_pages(addr, nbytes)
        resident_pages += r
        total_pages += t

    res = ProbeResult(
        mode="farmem" if args.farmem_direct else "baseline",
        num_tables=args.num_tables,
        num_embeddings=args.num_embeddings,
        embedding_dim=args.embedding_dim,
        bytes_total_weights=bytes_total,
        pages_total_weights_raw=raw_pages,
        pages_total_mincore_ranges=total_pages,
        pages_resident=resident_pages,
        resident_mib=(resident_pages * 4096) / (1024.0 * 1024.0),
        total_mapped_mib=(total_pages * 4096) / (1024.0 * 1024.0),
        resident_fraction=(resident_pages / total_pages) if total_pages > 0 else 0.0,
        fused_time_avg_s=float(avg),
        fused_time_std_s=float(std),
        farmem_stats_reset_rc=int(stats_reset_rc),
        train_faults_total=int(train_stats.get("faults_total", -1)),
        train_faults_get=int(train_stats.get("faults_get", -1)),
        train_faults_zero=int(train_stats.get("faults_zero", -1)),
        train_faults_wp=int(train_stats.get("faults_wp", -1)),
        train_evictions=int(train_stats.get("evictions", -1)),
        train_puts=int(train_stats.get("puts", -1)),
        train_bytes_get=int(train_stats.get("bytes_get", -1)),
        train_bytes_put=int(train_stats.get("bytes_put", -1)),
    )
    print(json.dumps(asdict(res), sort_keys=True))


if __name__ == "__main__":
    main()
