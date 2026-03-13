# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23982.94`
- farmem ops/sec: `1126.47`
- ops delta: `-95.303%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `6.239`
- p99 delta: `+11243.636%`

## Farmem Counters
- faults_total: `18221`
- faults_get: `3444`
- faults_zero: `5889`
- faults_wp: `8888`
- evictions: `5270`
- puts: `5267`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
