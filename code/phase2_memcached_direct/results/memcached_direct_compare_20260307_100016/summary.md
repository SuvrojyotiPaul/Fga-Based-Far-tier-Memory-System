# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23401.71`
- farmem ops/sec: `23639.53`
- ops delta: `+1.016%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `0.063`
- p99 delta: `+0.000%`

## Farmem Counters
- faults_get: `0`
- evictions: `0`
- puts: `0`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
