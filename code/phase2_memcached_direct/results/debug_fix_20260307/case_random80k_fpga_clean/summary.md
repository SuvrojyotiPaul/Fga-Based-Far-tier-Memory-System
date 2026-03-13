# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23550.39`
- farmem ops/sec: `36.21`
- ops delta: `-99.846%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `468.991`
- p99 delta: `+744330.159%`

## Farmem Counters
- faults_total: `131774`
- faults_get: `58739`
- faults_zero: `23298`
- faults_wp: `49736`
- evictions: `77974`
- puts: `45855`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
