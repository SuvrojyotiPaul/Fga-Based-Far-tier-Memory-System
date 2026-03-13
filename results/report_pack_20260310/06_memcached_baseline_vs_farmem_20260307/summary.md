# 06 - Memcached direct baseline vs farmem (sanity)

## Goal
Establish a clean baseline-vs-farmem comparison on Memcached direct integration.

## Main result
- Baseline ops/sec: `23626.86`
- Farmem ops/sec: `23815.27` (`+0.797%`)
- Baseline p99: `0.055 ms`
- Farmem p99: `0.063 ms` (`+14.545%`)
- Counters: no eviction/puts in this configuration (`evictions=0`, `puts=0`).

## Interpretation
This run is a low-pressure sanity point (not a heavy thrashing case).

## Files
- `source_summary.md`
- `source_summary.json`
