# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23434.11`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `0.215`
- p99 delta: `+241.270%`

## Farmem Counters
- faults_total: `29020`
- faults_get: `5425`
- faults_zero: `11777`
- faults_wp: `11818`
- evictions: `13139`
- puts: `9988`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
