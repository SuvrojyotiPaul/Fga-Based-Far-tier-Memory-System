# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23574.86`
- farmem ops/sec: `697.16`
- ops delta: `-97.043%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `7.519`
- p99 delta: `+11834.921%`

## Farmem Counters
- faults_total: `18353`
- faults_get: `3504`
- faults_zero: `5889`
- faults_wp: `8960`
- evictions: `5330`
- puts: `5294`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
