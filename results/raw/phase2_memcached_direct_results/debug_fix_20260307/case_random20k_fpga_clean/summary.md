# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23492.97`
- farmem ops/sec: `700.01`
- ops delta: `-97.020%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `7.551`
- p99 delta: `+11885.714%`

## Farmem Counters
- faults_total: `18390`
- faults_get: `3521`
- faults_zero: `5889`
- faults_wp: `8980`
- evictions: `5347`
- puts: `5311`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
