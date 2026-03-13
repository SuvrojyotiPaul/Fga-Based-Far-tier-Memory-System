# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23564.17`
- farmem ops/sec: `24.85`
- ops delta: `-99.895%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `688.127`
- p99 delta: `+1092165.079%`

## Farmem Counters
- faults_total: `131821`
- faults_get: `58720`
- faults_zero: `23298`
- faults_wp: `49803`
- evictions: `77955`
- puts: `45837`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
