# DRAM Comparison (Latest Full TorchRec Locality Test)

## Test context
- Result set:
  - `phase2_torchrec_direct/results/locality_campaign_complete_small_20260306/locality_results.csv`
- Locality points: 1.0, 0.5, 0.25, 0.1, 0.05
- Farmem near-memory cap: 16 MB (`FM_REDIS_DIRECT_RESIDENT_CAP_MB=16`)

## Peak process DRAM (RSS)
| Case | Peak RSS (KB) | Peak RSS (MB) | Percent of 16GB |
|---|---:|---:|---:|
| Baseline (same full test shape) | 365932 | 357.4 | 2.18% |
| Farmem (same full test shape) | 373840 | 365.1 | 2.23% |
| Baseline fused-only probe | 341920 | 333.9 | 2.04% |

## What this tells us
1. Baseline and farmem total process memory are both around 0.35 GB (not anywhere near 16 GB).
2. The 16 MB cap is **not** total process RSS; it is only the cap on farmem-managed resident pages.
3. For fused path comparison, baseline peak DRAM (~333.9 MB) is about **20.87x** the 16 MB near-memory cap.

## Source files
- Baseline full-shape RSS:
  - `phase2_torchrec_direct/results/memory_probe_20260306/baseline_hotset1_time_stderr.txt`
- Farmem full-shape RSS:
  - `phase2_torchrec_direct/results/memory_probe_20260306/farmem_hotset1_time_stderr.txt`
- Baseline fused-only RSS:
  - `phase2_torchrec_direct/results/memory_probe_20260306/fused_only_baseline_time_stderr.txt`
