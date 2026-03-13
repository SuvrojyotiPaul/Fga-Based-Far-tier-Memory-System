# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23759.60`
- farmem ops/sec: `22.74`
- ops delta: `-99.904%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `1097.727`
- p99 delta: `+1995767.273%`

## Farmem Counters
- faults_total: `131223`
- faults_get: `58427`
- faults_zero: `23298`
- faults_wp: `49498`
- evictions: `77662`
- puts: `45533`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
