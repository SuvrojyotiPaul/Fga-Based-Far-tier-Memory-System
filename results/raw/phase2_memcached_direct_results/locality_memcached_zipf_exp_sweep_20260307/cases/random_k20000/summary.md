# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23957.31`
- farmem ops/sec: `698.36`
- ops delta: `-97.085%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `7.551`
- p99 delta: `+13629.091%`

## Farmem Counters
- faults_total: `18373`
- faults_get: `3513`
- faults_zero: `5889`
- faults_wp: `8971`
- evictions: `5339`
- puts: `5303`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
