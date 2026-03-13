# 09 - TorchRec DLRM-style fused workload scale test

## Goal
Evaluate fused embedding workload as dataset scales while farmem cap is fixed.

## Workload/config
- Fused path only
- Cap: 16MB
- Workload sizes: 80MB, 160MB, 320MB
- Repeats: 5 (median reported)

## Main result
- 80MB: delta `+4.441%`
- 160MB: delta `+5.176%`
- 320MB: delta `+4.225%`
- Farmem resident memory stayed ~`15.87MB`, while baseline resident matched dataset size.
- Evictions rose with size: `16427 -> 36953 -> 77938`.

## Files
- `source_summary.md`
- `source_results.csv`
