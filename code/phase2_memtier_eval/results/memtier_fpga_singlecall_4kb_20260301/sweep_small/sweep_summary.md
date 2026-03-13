# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=256B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 69026.67 | 1405.00 | -97.96 | 0.111 | 9.407 | 8374.77 | 8796 | 3307 | 5489 | 7772 | 7772 |
| 20000 | 19.53 | 16 | 4096 | 68046.94 | 4785.19 | -92.97 | 0.111 | 6.335 | 5607.21 | 8369 | 2876 | 5493 | 4273 | 4273 |
| 20000 | 19.53 | 64 | 16384 | 68678.32 | 68462.87 | -0.31 | 0.111 | 0.111 | 0.00 | 5491 | 0 | 5491 | 0 | 0 |
