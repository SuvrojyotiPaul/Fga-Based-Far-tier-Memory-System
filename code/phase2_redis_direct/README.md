# Phase 2 Redis (Direct Integration, No Preload)

This workflow removes `LD_PRELOAD` and keeps evaluation simple.

## What this folder gives you

- `scripts/run_baseline_eval.sh`: run baseline Redis benchmark quickly.
- `scripts/run_compare_eval.sh`: compare baseline Redis vs your patched farmem Redis binary.
- `scripts/apply_allocator_patch.sh`: patch `zmalloc.c` + `Makefile` in Redis source.
- `scripts/build_farmem_redis.sh`: apply patch and build `redis-server-farmem` from Redis source.

## Prerequisites

- `redis-server`, `redis-cli`, `redis-benchmark` installed.
- Your FPGA transport/pager code already validated in:
  - `phase2_transport/`
  - `phase2_pager/`

## 1) Baseline only (works now)

```bash
cd "/home/paul/Memory project"
./phase2_redis_direct/scripts/run_baseline_eval.sh 6391 65536 1024 80000 ./phase2_redis_direct/results
```

Output summary:

- `phase2_redis_direct/results/baseline_summary.txt`

## 2) Build farmem Redis binary (direct allocator path, no preload)

```bash
cd "/home/paul/Memory project"
./phase2_redis_direct/scripts/build_farmem_redis.sh \
  /path/to/redis-source-root \
  ./phase2_redis_direct/bin/redis-server-farmem
```

This patches Redis source and adds `farmem_alloc.c/h` into Redis build, then produces:

- `phase2_redis_direct/bin/redis-server-farmem`

## 3) Baseline vs farmem

Place your patched Redis binary at:

- `phase2_redis_direct/bin/redis-server-farmem`

Then run:

```bash
cd "/home/paul/Memory project"
./phase2_redis_direct/scripts/run_compare_eval.sh \
  /usr/bin/redis-server \
  ./phase2_redis_direct/bin/redis-server-farmem \
  ./phase2_redis_direct/results
```

Stable/stronger farmem test example:

```bash
BENCH_CLIENTS=1 BENCH_PIPELINE=1 \
FM_REDIS_DIRECT_ENABLE=1 \
FM_REDIS_DIRECT_MMAP_THRESHOLD=1024 \
FM_REDIS_DIRECT_ARENA_MB=512 \
FM_REDIS_DIRECT_RESIDENT_CAP_MB=8 \
KEYS=20000 VALUE_BYTES=1024 REQUESTS=60000 \
BASELINE_PORT=6491 FARMEM_PORT=6492 \
./phase2_redis_direct/scripts/run_compare_eval.sh \
  /usr/bin/redis-server \
  ./phase2_redis_direct/bin/redis-server-farmem \
  ./phase2_redis_direct/results
```

Output summary:

- `phase2_redis_direct/results/compare_summary.txt`

## Notes

- This path is intentionally preload-free.
- Patch method is simple and localized to `src/zmalloc.c` + `src/Makefile`.
- Current allocator routes large allocations through `mmap` threshold path (`FM_REDIS_DIRECT_MMAP_THRESHOLD`), which is a clean stepping stone before wiring full userfaultfd pager arena.
