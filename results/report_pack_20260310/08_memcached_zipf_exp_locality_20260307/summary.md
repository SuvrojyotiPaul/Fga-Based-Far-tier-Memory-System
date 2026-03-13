# 08 - Memcached Zipf exponent locality sweep

## Goal
Quantify locality effect by sweeping Zipf exponent explicitly.

## Workload/config
- Patterns: random and zipf exponents 0.8, 1.0, 1.2, 1.5
- Keys: 20k, 40k, 80k
- Value: 1024B

## Main result
- For 20k keys, increasing skew improves farmem strongly:
- random => `-97.085%`
- zipf 0.8 => `-95.303%`
- zipf 1.0 => `-91.445%`
- zipf 1.2 => `-81.403%`
- zipf 1.5 => `-45.756%`

## Files
- `source_summary.csv`
- `source_summary.md`
