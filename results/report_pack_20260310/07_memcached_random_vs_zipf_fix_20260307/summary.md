# 07 - Memcached random vs zipf sweep (fixed)

## Goal
Compare random and skewed key distributions across dataset sizes.

## Workload/config
- Keys: 20k, 40k, 80k
- Value: 1024B
- Patterns: random vs zipf (aggregated sweep output)

## Main result examples
- 20k random: ops delta `-97.056%`
- 20k zipf: ops delta `-80.927%` (better than random)
- 80k random and 80k zipf are both very heavy-pressure and near total collapse.

## Files
- `source_summary.csv`
- `source_summary.md`
