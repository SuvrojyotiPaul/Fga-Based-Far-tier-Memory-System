# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23472.44`
- farmem ops/sec: `1043.47`
- ops delta: `-95.554%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `7.551`
- p99 delta: `+11885.714%`

## Farmem Counters
- faults_total: `36263`
- faults_get: `9535`
- faults_zero: `11777`
- faults_wp: `14951`
- evictions: `17249`
- puts: `12214`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
