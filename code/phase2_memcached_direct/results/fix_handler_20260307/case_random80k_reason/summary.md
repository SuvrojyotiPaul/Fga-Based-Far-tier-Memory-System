# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23515.65`
- farmem ops/sec: `31.88`
- ops delta: `-99.864%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `389.119`
- p99 delta: `+707389.091%`

## Farmem Counters
- faults_total: `133082`
- faults_get: `59372`
- faults_zero: `23298`
- faults_wp: `50412`
- evictions: `78607`
- puts: `46528`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
