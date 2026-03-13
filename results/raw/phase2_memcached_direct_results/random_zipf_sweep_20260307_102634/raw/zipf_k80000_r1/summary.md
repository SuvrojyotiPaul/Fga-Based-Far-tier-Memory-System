# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23411.57`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `176.127`
- p99 delta: `+279466.667%`

## Farmem Counters
- faults_total: `128140`
- faults_get: `56822`
- faults_zero: `23298`
- faults_wp: `48019`
- evictions: `76057`
- puts: `44417`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
