# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23548.94`
- farmem ops/sec: `397.93`
- ops delta: `-98.310%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `9.151`
- p99 delta: `+14425.397%`

## Farmem Counters
- faults_total: `36780`
- faults_get: `9649`
- faults_zero: `11777`
- faults_wp: `15354`
- evictions: `17363`
- puts: `12315`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
