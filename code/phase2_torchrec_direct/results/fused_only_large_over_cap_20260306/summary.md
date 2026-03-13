# Fused-Only Farmem Over-Cap Test (Latest)

## Configuration
- Path: `phase2_torchrec_direct/results/fused_only_large_over_cap_20260306`
- Model: fused-only (`FusedEmbeddingBagCollection`)
- Tables: `10`
- Embedding dim: `64`
- Embeddings per table: `32768`
- Batch size: `64`
- Num batches: `8`
- Epochs: `2`
- Farmem cap: `16 MB` (`FM_REDIS_DIRECT_RESIDENT_CAP_MB=16`)

## Workload size
- Raw embedding weights: `83,886,080 bytes` = `80.00 MiB`
- Over-cap ratio: `80.00 / 16.00 = 5.00x`

## Outcome
- `moved_weights=10`
- `fused_time_avg_s=0.024462318000587402`
- `fused_time_std_s=0.004868535999776213`

## Farmem stats (FPGA-backed path)
- `faults_total=40980`
- `faults_get=9`
- `faults_zero=20481`
- `faults_wp=20490`
- `evictions=16427`
- `puts=16427`
- `bytes_get=36864`
- `bytes_put=67284992`
- `resident_cap_pages=4096` (16MB / 4KB)
- `handler_failed=0`

## Process peak memory
- Peak RSS: `428020 KB` = `418.0 MiB`

## Source files
- Stdout: `phase2_torchrec_direct/results/fused_only_large_over_cap_20260306/fused_only_farmem_large_stdout.txt`
- Stderr (includes farmem stats): `phase2_torchrec_direct/results/fused_only_large_over_cap_20260306/fused_only_farmem_large_stderr.txt`
- Time report: `phase2_torchrec_direct/results/fused_only_large_over_cap_20260306/fused_only_farmem_large_time_stderr.txt`
