# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23686.92`
- farmem ops/sec: `34.47`
- ops delta: `-99.854%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `511.999`
- p99 delta: `+812596.825%`

## Farmem Counters
- faults_total: `131194`
- faults_get: `58420`
- faults_zero: `23298`
- faults_wp: `49476`
- evictions: `77655`
- puts: `45523`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
