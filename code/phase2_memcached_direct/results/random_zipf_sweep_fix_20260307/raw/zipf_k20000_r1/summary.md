# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23615.24`
- farmem ops/sec: `4504.12`
- ops delta: `-80.927%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `4.447`
- p99 delta: `+7985.455%`

## Farmem Counters
- faults_total: `17358`
- faults_get: `3001`
- faults_zero: `5889`
- faults_wp: `8468`
- evictions: `4827`
- puts: `4826`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
