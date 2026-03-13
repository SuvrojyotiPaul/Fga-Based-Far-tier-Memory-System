# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23557.59`
- farmem ops/sec: `2530.48`
- ops delta: `-89.258%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `6.047`
- p99 delta: `+9498.413%`

## Farmem Counters
- faults_total: `35768`
- faults_get: `9282`
- faults_zero: `11777`
- faults_wp: `14709`
- evictions: `16996`
- puts: `11993`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
