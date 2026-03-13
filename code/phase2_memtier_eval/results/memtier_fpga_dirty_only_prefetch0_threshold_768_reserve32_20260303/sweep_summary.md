# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 64832.85 | 2312.06 | -96.43 | 0.119 | 7.359 | 6084.03 | 17213 | 5407 | 5483 | 9899 | 6207 |
| 20000 | 19.53 | 16 | 4096 | 64373.11 | 5217.96 | -91.89 | 0.119 | 6.047 | 4981.51 | 14857 | 3233 | 5482 | 4652 | 4651 |
| 20000 | 19.53 | 64 | 16384 | 64876.83 | 64007.14 | -1.34 | 0.119 | 0.119 | 0.00 | 10966 | 0 | 5483 | 0 | 0 |
