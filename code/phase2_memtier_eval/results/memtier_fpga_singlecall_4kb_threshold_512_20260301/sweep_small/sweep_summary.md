# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=512B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 68194.13 | 1399.74 | -97.95 | 0.111 | 9.407 | 8374.77 | 8793 | 3302 | 5491 | 7769 | 7769 |
| 20000 | 19.53 | 16 | 4096 | 68006.36 | 4557.33 | -93.30 | 0.111 | 6.687 | 5924.32 | 8223 | 2732 | 5491 | 4127 | 4127 |
| 20000 | 19.53 | 64 | 16384 | 67838.07 | 67997.57 | 0.24 | 0.111 | 0.111 | 0.00 | 5491 | 0 | 5491 | 0 | 0 |
