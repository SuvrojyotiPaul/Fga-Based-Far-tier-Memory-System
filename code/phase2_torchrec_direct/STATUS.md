# TorchRec Direct Integration Status

## Cleanup done
- Removed preload path folder: `phase2_torchrec_preload/`
- Reverted preload-only header alignment tweak in `phase2_redis_direct/scaffold/farmem_alloc.c`

## Direct integration implemented
- Built direct allocator shared library (no LD_PRELOAD):
  - `phase2_torchrec_direct/build/libfarmem_alloc_direct.so`
- Added TorchRec helper:
  - `torchrec/benchmarks/farmem_direct_allocator.py`
- Patched benchmark to support direct mode:
  - `torchrec/benchmarks/ebc_benchmarks.py`
  - new flags: `--farmem_direct --farmem_lib_path`

## Smoke test outputs
- Direct+FPGA benchmark smoke (shows moved_weights lines):
  - `phase2_torchrec_direct/smoke_scaling_direct_fpga.txt`
- Baseline benchmark smoke (same mode, no farmem_direct):
  - `phase2_torchrec_direct/smoke_scaling_baseline.txt`

## Quick run commands
1) Build:
`./phase2_torchrec_direct/scripts/build_direct_lib.sh`

2) Run direct integration:
`FM_REDIS_DIRECT_ENABLE=1 FM_REDIS_DIRECT_USE_FPGA=1 FM_FP_LIB_PATH="/home/paul/Memory project/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API/libokFrontPanel.so" LD_LIBRARY_PATH="/home/paul/Memory project/FrontPanel-Ubuntu24.04LTS-x64-5.3.6/API:${LD_LIBRARY_PATH:-}" ./phase2_torchrec_direct/scripts/run_torchrec_direct.sh "/home/paul/Memory project/torchrec" ebc_comparison_dlrm`
