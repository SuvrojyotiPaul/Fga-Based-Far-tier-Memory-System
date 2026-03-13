# 12 - GAPBS cap sweep at fixed g16 (repeats=3)

## Goal
At fixed workload pressure (g16), find cap knee directly.

## Workload/config
- Kernel: BFS
- Scale: g16
- Caps swept: 16MB, 32MB, 64MB
- Repeats: 3

## Main result
- 16MB cap: delta `+1782.639%`, heavy paging (`faults_get=4409`, `evictions=6667`, `puts=4681`)
- 32MB cap: delta `+2.759%`, no paging traffic
- 64MB cap: delta `+18.571%`, no paging traffic (timing-noise region due very small absolute times)

## Interpretation
For this workload, the practical knee is between 16MB and 32MB.

## Files
- `source_summary.md`
- `source_summary.csv`
- `source_runs.csv`
