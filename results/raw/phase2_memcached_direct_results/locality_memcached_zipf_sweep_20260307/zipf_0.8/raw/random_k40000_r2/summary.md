# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23374.12`
- farmem ops/sec: `397.32`
- ops delta: `-98.300%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `9.151`
- p99 delta: `+14425.397%`

## Farmem Counters
- faults_total: `36769`
- faults_get: `9643`
- faults_zero: `11777`
- faults_wp: `15349`
- evictions: `17357`
- puts: `12311`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
