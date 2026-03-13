# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=1024B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 67179.68 | 1418.79 | -97.89 | 0.111 | 9.343 | 8317.12 | 8784 | 3301 | 5483 | 7760 | 7760 |
| 20000 | 19.53 | 16 | 4096 | 67953.55 | 4862.75 | -92.84 | 0.111 | 6.303 | 5578.38 | 8380 | 2897 | 5483 | 4284 | 4284 |
| 20000 | 19.53 | 64 | 16384 | 66249.37 | 67013.35 | 1.15 | 0.111 | 0.111 | 0.00 | 5482 | 0 | 5482 | 0 | 0 |
