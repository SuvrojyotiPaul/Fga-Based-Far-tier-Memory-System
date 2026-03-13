# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23748.25`
- farmem ops/sec: `4416.56`
- ops delta: `-81.403%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `4.447`
- p99 delta: `+6958.730%`

## Farmem Counters
- faults_total: `17297`
- faults_get: `2965`
- faults_zero: `5889`
- faults_wp: `8443`
- evictions: `4791`
- puts: `4790`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
