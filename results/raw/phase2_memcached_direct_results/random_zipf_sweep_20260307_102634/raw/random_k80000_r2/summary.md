# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23567.81`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `765.951`
- p99 delta: `+1392538.182%`

## Farmem Counters
- faults_total: `129039`
- faults_get: `57270`
- faults_zero: `23298`
- faults_wp: `48471`
- evictions: `76505`
- puts: `44713`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
