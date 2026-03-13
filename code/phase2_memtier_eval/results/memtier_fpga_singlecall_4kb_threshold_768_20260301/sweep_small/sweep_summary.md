# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 67515.01 | 1428.42 | -97.88 | 0.119 | 9.343 | 7751.26 | 8795 | 3313 | 5482 | 7771 | 7771 |
| 20000 | 19.53 | 16 | 4096 | 68230.96 | 4884.10 | -92.84 | 0.111 | 6.335 | 5607.21 | 8386 | 2903 | 5483 | 4290 | 4290 |
| 20000 | 19.53 | 64 | 16384 | 66199.67 | 65662.84 | -0.81 | 0.127 | 0.127 | 0.00 | 5483 | 0 | 5483 | 0 | 0 |
