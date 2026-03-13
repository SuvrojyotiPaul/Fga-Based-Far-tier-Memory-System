# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23666.81`
- farmem ops/sec: `397.60`
- ops delta: `-98.320%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `9.151`
- p99 delta: `+14425.397%`

## Farmem Counters
- faults_total: `36781`
- faults_get: `9650`
- faults_zero: `11777`
- faults_wp: `15354`
- evictions: `17364`
- puts: `12316`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
