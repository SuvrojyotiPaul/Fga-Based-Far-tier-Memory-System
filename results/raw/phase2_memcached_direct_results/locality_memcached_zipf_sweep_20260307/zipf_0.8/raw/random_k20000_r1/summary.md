# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23952.24`
- farmem ops/sec: `698.41`
- ops delta: `-97.084%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `7.455`
- p99 delta: `+13454.545%`

## Farmem Counters
- faults_total: `18378`
- faults_get: `3515`
- faults_zero: `5889`
- faults_wp: `8974`
- evictions: `5341`
- puts: `5305`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
