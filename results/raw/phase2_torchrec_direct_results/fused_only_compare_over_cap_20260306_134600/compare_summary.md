# Fused-Only Baseline vs Farmem (Over-Cap)

## Workload
- Raw fused embedding weights: `80.00 MiB`
- Farmem near-memory cap: `16.00 MiB`
- Over-cap ratio: `5.00x`

## Timing
- Baseline fused avg: `0.019446382 s`
- Farmem fused avg: `0.020119764 s`
- Delta (farmem vs baseline): `+3.463%`

## Peak Process DRAM (RSS)
- Baseline RSS: `400.6 MiB`
- Farmem RSS: `418.1 MiB`

## Farmem Runtime Stats
- `[farmem_direct_stats] faults_total=40980 faults_get=9 faults_zero=20481 faults_wp=20490 evictions=16427 puts=16427 bytes_get=36864 bytes_put=67284992 prefetched_pages=0 resident_cap_pages=4096 reserve_pages=32 high_watermark=4064 prefetch_pages=0 arena_pages=131072 handler_failed=0 use_fpga_io=1 writeprotect_enabled=1`

## Files
- `baseline_stdout.txt`, `baseline_stderr.txt`, `baseline_time.txt`
- `farmem_stdout.txt`, `farmem_stderr.txt`, `farmem_time.txt`
