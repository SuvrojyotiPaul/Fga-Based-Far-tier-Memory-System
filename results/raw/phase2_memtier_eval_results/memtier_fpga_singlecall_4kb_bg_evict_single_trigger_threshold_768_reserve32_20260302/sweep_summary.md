# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 65076.73 | 1472.41 | -97.74 | 0.111 | 9.215 | 8201.80 | 8959 | 3476 | 5483 | 7968 | 7968 |
| 20000 | 19.53 | 16 | 4096 | 64723.92 | 5368.09 | -91.71 | 0.119 | 6.047 | 4981.51 | 8779 | 3296 | 5483 | 4716 | 4716 |
| 20000 | 19.53 | 64 | 16384 | 64618.73 | 64731.93 | 0.18 | 0.119 | 0.111 | -6.72 | 5482 | 0 | 5482 | 0 | 0 |
