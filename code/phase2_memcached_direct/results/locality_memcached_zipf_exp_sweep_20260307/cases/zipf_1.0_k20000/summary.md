# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23660.30`
- farmem ops/sec: `2024.04`
- ops delta: `-91.445%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `6.015`
- p99 delta: `+9447.619%`

## Farmem Counters
- faults_total: `17958`
- faults_get: `3306`
- faults_zero: `5889`
- faults_wp: `8763`
- evictions: `5132`
- puts: `5132`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
