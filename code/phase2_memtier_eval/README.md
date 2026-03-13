# Phase2 Memtier Evaluation (Isolated)

This folder is intentionally separate from `phase2_redis_direct`.
If you want to remove all memtier experiments, you can delete this folder only.

## What this does

- Runs baseline Redis vs farmem Redis using `memtier_benchmark`.
- Captures load and run JSON/text outputs for both modes.
- Produces a compare summary with throughput and latency deltas.

## Files

- `scripts/run_memtier_compare.sh`: one baseline-vs-farmem compare run.
- `scripts/run_memtier_sweep.sh`: multiple compare runs across key/cap grids.
- `results/`: generated outputs.

## Prerequisites

- Baseline Redis binary: `/usr/bin/redis-server`
- Farmem Redis binary: `./phase2_redis_direct/bin/redis-server-farmem`
- `memtier_benchmark` installed and in `PATH`
- `redis-cli` installed
- `jq` installed

## One compare run

```bash
cd "/home/paul/Memory project"

KEYS=131072 \
VALUE_BYTES=1024 \
RUN_TEST_TIME=60 \
FM_REDIS_DIRECT_ENABLE=1 \
FM_REDIS_DIRECT_MMAP_THRESHOLD=1024 \
FM_REDIS_DIRECT_ARENA_MB=512 \
FM_REDIS_DIRECT_RESIDENT_CAP_MB=8 \
./phase2_memtier_eval/scripts/run_memtier_compare.sh \
  /usr/bin/redis-server \
  ./phase2_redis_direct/bin/redis-server-farmem \
  ./phase2_memtier_eval/results/latest
```

## Sweep runs

```bash
cd "/home/paul/Memory project"

KEYS_LIST="20000 80000 160000" \
CAP_MB_LIST="8 16 32" \
VALUE_BYTES=1024 \
RUN_TEST_TIME=45 \
./phase2_memtier_eval/scripts/run_memtier_sweep.sh \
  /usr/bin/redis-server \
  ./phase2_redis_direct/bin/redis-server-farmem \
  ./phase2_memtier_eval/results/sweep_latest
```

Main outputs:

- `.../compare_summary.txt` (single compare)
- `.../sweep_summary.csv` and `.../sweep_summary.md` (sweep)

