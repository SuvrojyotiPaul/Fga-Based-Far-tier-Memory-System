# Phase 2 GAPBS Direct Benchmark

This folder runs GAPBS baseline vs FPGA-backed farmem without `LD_PRELOAD`.

## What this uses

- GAPBS source in `phase2_gapbs_direct/gapbs-src`
- Direct allocator library: `phase2_torchrec_direct/build/libfarmem_alloc_direct.so`
- Targeted source-level routing in farmem build copy (`new[]/delete[]/realloc` in GAPBS core containers/build path are rewritten to `farmem_*` APIs during build)

## Build

```bash
cd "/home/paul/Memory project"
./phase2_gapbs_direct/scripts/build_gapbs_direct.sh
```

## Run compare

```bash
cd "/home/paul/Memory project"
./phase2_gapbs_direct/scripts/run_gapbs_compare.sh
```

Optional knobs:

- `SCALES` (default: `18 19 20`)
- `BFS_TRIALS` (default: `3`)
- `PR_ITERS` (default: `20`)
- farmem envs:
  - `FM_REDIS_DIRECT_RESIDENT_CAP_MB` (default: `16`)
  - `FM_REDIS_DIRECT_ARENA_MB` (default: `512`)
  - `FM_REDIS_DIRECT_MMAP_THRESHOLD` (default: `768`)
  - `FM_REDIS_DIRECT_RESERVE_PAGES` (default: `32`)
  - `FM_REDIS_DIRECT_PREFETCH_PAGES` (default: `0`)

Example:

```bash
FM_REDIS_DIRECT_RESIDENT_CAP_MB=16 \
SCALES="18 19 20" \
./phase2_gapbs_direct/scripts/run_gapbs_compare.sh \
  phase2_gapbs_direct/results/gapbs_compare_example
```

Outputs:

- `summary.csv`
- `summary.md`
- raw logs in `baseline/*.txt` and `farmem/*.txt`
