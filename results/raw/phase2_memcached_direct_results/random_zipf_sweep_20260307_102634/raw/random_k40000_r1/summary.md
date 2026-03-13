# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23301.76`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `0.135`
- p99 delta: `+145.455%`

## Farmem Counters
- faults_total: `29018`
- faults_get: `5424`
- faults_zero: `11777`
- faults_wp: `11817`
- evictions: `13138`
- puts: `9988`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
