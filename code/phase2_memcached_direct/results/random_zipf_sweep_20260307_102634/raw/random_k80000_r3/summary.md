# Memcached Direct Integration: Baseline vs Farmem

## Throughput/Latency
- baseline ops/sec: `23292.94`
- farmem ops/sec: `0.00`
- ops delta: `-100.000%`
- baseline p99 latency (ms): `0.055`
- farmem p99 latency (ms): `364.543`
- p99 delta: `+662705.455%`

## Farmem Counters
- faults_total: `128298`
- faults_get: `56913`
- faults_zero: `23298`
- faults_wp: `48087`
- evictions: `76148`
- puts: `44340`

## Files
- `baseline/load.txt`, `baseline/run.txt`, `baseline/memcached.log`
- `farmem/load.txt`, `farmem/run.txt`, `farmem/memcached.log`
