# TorchRec Direct Integration (No Preload)

This path integrates farmem directly into the existing TorchRec benchmark by
moving embedding table weight tensors onto memory returned by `farmem_malloc`.

No `LD_PRELOAD` is used.

## 1) Build the direct allocator library

```bash
cd "/home/paul/Memory project"
./phase2_torchrec_direct/scripts/build_direct_lib.sh
```

Build output:

`phase2_torchrec_direct/build/libfarmem_alloc_direct.so`

## 2) Run baseline TorchRec (no farmem direct)

```bash
cd "/home/paul/Memory project"
. .venvs/torchrec/bin/activate
cd torchrec/benchmarks
python ebc_benchmarks.py --cpu_only --mode ebc_comparison_dlrm
```

## 3) Run TorchRec with direct farmem integration

```bash
cd "/home/paul/Memory project"
. .venvs/torchrec/bin/activate
FM_REDIS_DIRECT_ENABLE=1 \
FM_REDIS_DIRECT_USE_FPGA=1 \
FM_REDIS_DIRECT_MMAP_THRESHOLD=768 \
FM_REDIS_DIRECT_ARENA_MB=512 \
FM_REDIS_DIRECT_RESIDENT_CAP_MB=16 \
FM_REDIS_DIRECT_RESERVE_PAGES=32 \
FM_REDIS_DIRECT_PREFETCH_PAGES=0 \
FM_FP_LIB_PATH="/home/paul/Memory project/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so" \
LD_LIBRARY_PATH="/home/paul/Memory project/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API:${LD_LIBRARY_PATH:-}" \
./phase2_torchrec_direct/scripts/run_torchrec_direct.sh "/home/paul/Memory project/torchrec" ebc_comparison_dlrm
```

You should see lines like:

`farmem_direct moved_weights=<N> module=...`

which confirms direct integration is active.

## 4) Run completed locality campaign (baseline vs farmem)

This runs multiple `--hotset_fraction` points and writes one CSV summary:

```bash
cd "/home/paul/Memory project"
TIMEOUT_S=180 \
FM_REDIS_DIRECT_USE_FPGA=1 \
FM_REDIS_DIRECT_MMAP_THRESHOLD=768 \
FM_REDIS_DIRECT_ARENA_MB=512 \
FM_REDIS_DIRECT_RESIDENT_CAP_MB=16 \
FM_REDIS_DIRECT_RESERVE_PAGES=32 \
./phase2_torchrec_direct/scripts/run_torchrec_locality_campaign.sh
```

Main outputs:
- `locality_results.csv`
- `locality_summary.txt`
