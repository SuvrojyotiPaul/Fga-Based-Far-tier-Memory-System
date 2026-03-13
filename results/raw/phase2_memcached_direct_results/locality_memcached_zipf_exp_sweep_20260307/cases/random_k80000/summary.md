# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23840.55`
- farmem ops/sec: `36.54`
- ops delta: `-99.847%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `655.359`
- p99 delta: `+1040152.381%`

## Farmem Counters
- faults_total: `131730`
- faults_get: `58729`
- faults_zero: `23298`
- faults_wp: `49703`
- evictions: `77964`
- puts: `45839`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
