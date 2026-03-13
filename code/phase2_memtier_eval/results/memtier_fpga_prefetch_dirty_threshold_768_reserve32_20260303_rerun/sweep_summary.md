# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 64864.23 | 2281.07 | -96.48 | 0.119 | 7.391 | 6110.92 | 17143 | 5370 | 5483 | 9862 | 6182 |
| 20000 | 19.53 | 16 | 4096 | 64082.06 | 5150.22 | -91.96 | 0.119 | 6.047 | 4981.51 | 14861 | 3235 | 5483 | 4655 | 4654 |
| 20000 | 19.53 | 64 | 16384 | 64949.94 | 64387.12 | -0.87 | 0.119 | 0.119 | 0.00 | 10964 | 0 | 5482 | 0 | 0 |
