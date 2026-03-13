# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23368.12`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `3162.111`
- p99 delta: `+5019123.810%`

## Farmem Counters
- faults_total: `131937`
- faults_get: `58718`
- faults_zero: `23298`
- faults_wp: `49921`
- evictions: `77953`
- puts: `45868`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
