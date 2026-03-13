# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23931.45`
- farmem ops/sec: `25.00`
- ops delta: `-99.896%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `995.327`
- p99 delta: `+1579784.127%`

## Farmem Counters
- faults_total: `131720`
- faults_get: `58730`
- faults_zero: `23298`
- faults_wp: `49692`
- evictions: `77965`
- puts: `45829`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
