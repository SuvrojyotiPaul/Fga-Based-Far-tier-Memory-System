# 11 - GAPBS clean BFS sweep (g14/g15/g16, repeats=3)

## Goal
Add a different workload family (graph analytics) and find the scale knee.

## Workload/config
- Kernel: BFS
- Scales: g14, g15, g16
- Repeats: 3
- Farmem cap: 16MB

## Main result
- g14: delta `+0.000%`, no paging traffic
- g15: delta `+0.000%`, no paging traffic
- g16: delta `+1800.000%`, with heavy paging
- g16 counters (median): `faults_get=4412`, `evictions=6670`, `puts=4681`

## Interpretation
Strong knee behavior: below knee near-baseline, above knee severe thrashing.

## Files
- `source_summary.md`
- `source_summary.csv`
- `source_runs.csv`
