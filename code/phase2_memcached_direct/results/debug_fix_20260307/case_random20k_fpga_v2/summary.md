# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `16706.11`
- farmem ops/sec: `682.71`
- ops delta: `-95.913%`
- baseline p99 latency (ms): `0.079`
- farmem p99 latency (ms): `7.423`
- p99 delta: `+9296.203%`

## Farmem Counters
- faults_total: `18219`
- faults_get: `3438`
- faults_zero: `5889`
- faults_wp: `8892`
- evictions: `5264`
- puts: `5228`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
