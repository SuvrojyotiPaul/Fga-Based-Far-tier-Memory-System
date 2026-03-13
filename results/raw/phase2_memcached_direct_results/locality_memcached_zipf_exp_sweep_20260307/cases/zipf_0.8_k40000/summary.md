# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23511.40`
- farmem ops/sec: `578.35`
- ops delta: `-97.540%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `9.023`
- p99 delta: `+14222.222%`

## Farmem Counters
- faults_total: `36477`
- faults_get: `9635`
- faults_zero: `11777`
- faults_wp: `15065`
- evictions: `17349`
- puts: `12281`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
