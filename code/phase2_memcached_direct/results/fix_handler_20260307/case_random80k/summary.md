# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23688.69`
- farmem ops/sec: `18.44`
- ops delta: `-99.922%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `1056.767`
- p99 delta: `+1677307.937%`

## Farmem Counters
- faults_total: `132553`
- faults_get: `59082`
- faults_zero: `23298`
- faults_wp: `50172`
- evictions: `78317`
- puts: `46201`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
