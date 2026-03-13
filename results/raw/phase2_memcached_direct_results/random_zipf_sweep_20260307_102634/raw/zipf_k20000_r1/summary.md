# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23576.23`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.063`
- farmem p99 latency (ms): `0.127`
- p99 delta: `+101.587%`

## Farmem Counters
- faults_total: `12171`
- faults_get: `346`
- faults_zero: `5889`
- faults_wp: `5936`
- evictions: `2172`
- puts: `2172`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
