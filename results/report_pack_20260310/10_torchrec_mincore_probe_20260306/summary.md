# 10 - TorchRec mincore residency probe (apples-to-apples memory proof)

## Goal
Measure resident pages directly for baseline vs farmem on the same embedding range.

## Workload/config
- 80MB fused embedding region
- Cap: 16MB
- mincore() used to count resident pages in mapped weight ranges

## Main result
- Baseline resident: `20490 pages` (`80.039 MiB`)
- Farmem resident: `4064 pages` (`15.875 MiB`)
- Resident fraction in farmem: `0.198341`

## Why important
This is direct evidence that farmem enforces DRAM residency reduction on the target memory region.

## Files
- `source_summary.md`
- `source_baseline.jsonl`
- `source_farmem.jsonl`
