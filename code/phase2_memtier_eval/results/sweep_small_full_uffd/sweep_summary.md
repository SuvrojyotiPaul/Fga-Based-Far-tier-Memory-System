# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=256B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 64173.92 | 497.00 | -99.23 | 0.119 | 27.519 | 23025.21 | 6885 | 1396 | 5489 | 5861 | 5861 |
| 20000 | 19.53 | 16 | 4096 | 64127.16 | 1764.46 | -97.25 | 0.119 | 18.431 | 15388.24 | 6549 | 1058 | 5491 | 2453 | 2453 |
| 20000 | 19.53 | 64 | 16384 | 64123.04 | 63997.64 | -0.20 | 0.119 | 0.119 | 0.00 | 5493 | 0 | 5493 | 0 | 0 |
