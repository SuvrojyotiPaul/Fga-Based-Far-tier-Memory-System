# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23470.48`
- farmem ops/sec: `46.92`
- ops delta: `-99.800%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `413.695`
- p99 delta: `+656558.730%`

## Farmem Counters
- faults_total: `133106`
- faults_get: `59345`
- faults_zero: `23298`
- faults_wp: `50463`
- evictions: `78580`
- puts: `46436`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
