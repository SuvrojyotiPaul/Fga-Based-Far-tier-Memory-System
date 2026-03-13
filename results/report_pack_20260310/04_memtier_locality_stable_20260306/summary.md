# 04 - Memtier locality campaign (stable run)

## Goal
Show how locality pattern changes farm-memory performance under fixed cap pressure.

## Workload/config
- Cap: 16MB (4096 pages)
- Dataset: 64MB (65536 keys x 1024B)
- Ratio: 1:10
- Patterns: uniform, gaussian (various stddev), zipf (0.8/1.0/1.2/1.5)

## Main result
- Uniform random is worst: run delta around `-96.65%`.
- Stronger skew helps significantly: zipf 1.5 run delta `-29.53%`.
- Counters align with this trend: fewer GET/evictions/puts at higher skew.

## Files
- `source_locality_summary.md`
- `source_locality_summary.csv`
