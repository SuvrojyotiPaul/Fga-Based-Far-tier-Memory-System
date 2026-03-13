# Phase 2 Memcached Direct (No Preload)

This flow benchmarks Memcached with `memtier_benchmark` using two binaries:

- `memcached-baseline`: upstream Memcached build.
- `memcached-farmem`: source-patched build where slab page allocation path in `slabs.c` calls `farmem_malloc/farmem_free` directly.

No `LD_PRELOAD` is used.

## Build

```bash
cd "/home/paul/Memory project"
./phase2_memcached_direct/scripts/build_memcached_direct.sh
```

Outputs:

- `phase2_memcached_direct/bin/memcached-baseline`
- `phase2_memcached_direct/bin/memcached-farmem`

## Run Baseline vs Farmem

```bash
cd "/home/paul/Memory project"
./phase2_memcached_direct/scripts/run_memcached_compare.sh
```

Outputs a timestamped folder:

- `phase2_memcached_direct/results/memcached_direct_compare_*/summary.md`
- `phase2_memcached_direct/results/memcached_direct_compare_*/summary.json`

## Important Environment Knobs

- `FM_REDIS_DIRECT_USE_FPGA=1` to use FPGA path (default in run script).
- `FM_REDIS_DIRECT_RESIDENT_CAP_MB=16` DRAM cap inside farmem allocator.
- `FM_REDIS_DIRECT_MMAP_THRESHOLD=768` allocation threshold in bytes.
- `MEMCACHED_MEM_MB=256` memcached heap cap for both baseline and farmem runs.
