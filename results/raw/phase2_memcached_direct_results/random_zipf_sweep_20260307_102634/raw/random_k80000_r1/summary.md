# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23541.85`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `2179.071`
- p99 delta: `+3458742.857%`

## Farmem Counters
- faults_total: `133202`
- faults_get: `59340`
- faults_zero: `23298`
- faults_wp: `50563`
- evictions: `78575`
- puts: `46636`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
