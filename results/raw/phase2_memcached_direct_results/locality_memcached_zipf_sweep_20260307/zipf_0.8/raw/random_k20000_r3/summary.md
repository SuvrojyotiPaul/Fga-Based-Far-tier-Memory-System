# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23728.60`
- farmem ops/sec: `698.05`
- ops delta: `-97.058%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `7.423`
- p99 delta: `+11682.540%`

## Farmem Counters
- faults_total: `18374`
- faults_get: `3513`
- faults_zero: `5889`
- faults_wp: `8972`
- evictions: `5339`
- puts: `5303`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
