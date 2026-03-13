# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23388.39`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `0.183`
- p99 delta: `+190.476%`

## Farmem Counters
- faults_total: `12119`
- faults_get: `324`
- faults_zero: `5889`
- faults_wp: `5906`
- evictions: `2150`
- puts: `2150`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
