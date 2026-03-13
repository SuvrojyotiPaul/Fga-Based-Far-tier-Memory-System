# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 65096.79 | 1477.68 | -97.73 | 0.111 | 9.151 | 8144.14 | 8980 | 3498 | 5482 | 7989 | 7989 |
| 20000 | 19.53 | 16 | 4096 | 64625.53 | 5331.00 | -91.75 | 0.119 | 6.047 | 4981.51 | 8780 | 3297 | 5483 | 4717 | 4717 |
| 20000 | 19.53 | 64 | 16384 | 64768.32 | 63882.00 | -1.37 | 0.111 | 0.119 | 7.21 | 5480 | 0 | 5480 | 0 | 0 |
