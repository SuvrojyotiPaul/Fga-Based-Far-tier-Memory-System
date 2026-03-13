# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23814.96`
- farmem ops/sec: `12918.09`
- ops delta: `-45.756%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `1.335`
- p99 delta: `+2019.048%`

## Farmem Counters
- faults_total: `15241`
- faults_get: `1900`
- faults_zero: `5889`
- faults_wp: `7452`
- evictions: `3726`
- puts: `3726`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
