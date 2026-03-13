# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23787.05`
- farmem ops/sec: `2532.46`
- ops delta: `-89.354%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `6.015`
- p99 delta: `+10836.364%`

## Farmem Counters
- faults_total: `35775`
- faults_get: `9286`
- faults_zero: `11777`
- faults_wp: `14712`
- evictions: `17000`
- puts: `11997`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
