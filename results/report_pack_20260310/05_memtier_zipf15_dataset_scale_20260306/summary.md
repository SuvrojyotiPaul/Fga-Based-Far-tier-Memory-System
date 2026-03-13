# 05 - Memtier dataset scale at fixed locality (Zipf 1.5)

## Goal
Check if the locality advantage holds as dataset size grows while cap is fixed.

## Workload/config
- Pattern: Zipf exponent 1.5
- Cap: 16MB
- Dataset sizes: 64MB, 128MB, 256MB

## Main result
- Farmem delta worsens gradually with size:
- 64MB => `-29.53%`
- 128MB => `-34.86%`
- 256MB => `-37.27%`
- Paging counters increase with dataset size (more GET/evictions/puts).

## Files
- `source_dataset_scale_summary.md`
- `source_dataset_scale_summary.csv`
