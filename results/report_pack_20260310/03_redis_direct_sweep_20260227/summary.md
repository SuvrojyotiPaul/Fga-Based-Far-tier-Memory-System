# 03 - Redis direct sweep (baseline vs farmem)

## Goal
Measure how farm-memory behaves under Redis load while varying keyspace size and resident cap.

## Workload/config
- Value size: 1024B
- Requests: 80000
- Clients: 1
- Pipeline: 1
- Arena: 512MB
- Threshold: 1024B
- Keys: 20k, 80k, 160k
- Cap: 8MB, 16MB, 32MB

## Main result
- Smaller caps show larger penalties.
- Example: 20k keys, 8MB cap => GET delta `-25.90%`.
- Example: 20k keys, 32MB cap => GET delta `+0.21%` (near baseline).

## Files
- `source_sweep_summary.md`
- `source_sweep_summary.csv`
