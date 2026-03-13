# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23523.72`
- farmem ops/sec: `397.28`
- ops delta: `-98.311%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `9.151`
- p99 delta: `+14425.397%`

## Farmem Counters
- faults_total: `36768`
- faults_get: `9642`
- faults_zero: `11777`
- faults_wp: `15349`
- evictions: `17356`
- puts: `12310`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
