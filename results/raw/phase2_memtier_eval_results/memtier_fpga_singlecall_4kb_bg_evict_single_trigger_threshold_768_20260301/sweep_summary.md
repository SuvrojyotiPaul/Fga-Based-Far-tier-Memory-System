# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 68221.46 | 1344.96 | -98.03 | 0.111 | 9.215 | 8201.80 | 9067 | 3585 | 5482 | 8300 | 8300 |
| 20000 | 19.53 | 16 | 4096 | 67950.77 | 4550.57 | -93.30 | 0.111 | 6.079 | 5376.58 | 8782 | 3299 | 5483 | 4943 | 4943 |
| 20000 | 19.53 | 64 | 16384 | 68172.07 | 67717.53 | -0.67 | 0.111 | 0.111 | 0.00 | 5483 | 0 | 5483 | 0 | 0 |
