# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23718.46`
- farmem ops/sec: `698.33`
- ops delta: `-97.056%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `7.487`
- p99 delta: `+13512.727%`

## Farmem Counters
- faults_total: `18367`
- faults_get: `3509`
- faults_zero: `5889`
- faults_wp: `8969`
- evictions: `5335`
- puts: `5300`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
