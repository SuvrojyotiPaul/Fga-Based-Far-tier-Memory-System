# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23626.86`
- farmem ops/sec: `23815.27`
- ops delta: `+0.797%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `0.063`
- p99 delta: `+14.545%`

## Farmem Counters
- faults_total: `6146`
- faults_get: `0`
- faults_zero: `3073`
- faults_wp: `3073`
- evictions: `0`
- puts: `0`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
