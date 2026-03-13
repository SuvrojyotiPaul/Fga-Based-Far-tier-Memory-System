# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23479.75`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `0.207`
- p99 delta: `+276.364%`

## Farmem Counters
- faults_get: `12532`
- evictions: `23062`
- puts: `14538`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
