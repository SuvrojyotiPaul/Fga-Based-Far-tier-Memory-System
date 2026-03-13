# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23801.55`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `1359.871`
- p99 delta: `+2158425.397%`

## Farmem Counters
- faults_total: `129655`
- faults_get: `57599`
- faults_zero: `23298`
- faults_wp: `48758`
- evictions: `76834`
- puts: `45015`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
