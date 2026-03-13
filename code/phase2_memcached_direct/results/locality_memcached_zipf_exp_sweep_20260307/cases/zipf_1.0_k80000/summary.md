# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23330.56`
- farmem ops/sec: `25.40`
- ops delta: `-99.891%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `561.151`
- p99 delta: `+890615.873%`

## Farmem Counters
- faults_total: `132451`
- faults_get: `59073`
- faults_zero: `23298`
- faults_wp: `50080`
- evictions: `78308`
- puts: `46180`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
