# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23927.98`
- farmem ops/sec: `10034.43`
- ops delta: `-58.064%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `2.623`
- p99 delta: `+4669.091%`

## Farmem Counters
- faults_total: `33493`
- faults_get: `7986`
- faults_zero: `11777`
- faults_wp: `13730`
- evictions: `15700`
- puts: `11270`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
