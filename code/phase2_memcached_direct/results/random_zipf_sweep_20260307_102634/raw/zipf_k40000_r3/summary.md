# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23739.01`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `0.127`
- p99 delta: `+101.587%`

## Farmem Counters
- faults_total: `29036`
- faults_get: `5434`
- faults_zero: `11777`
- faults_wp: `11825`
- evictions: `13148`
- puts: `9988`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
