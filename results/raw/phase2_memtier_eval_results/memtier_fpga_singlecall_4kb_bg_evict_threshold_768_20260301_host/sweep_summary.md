# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 67972.44 | 1233.14 | -98.19 | 0.111 | 4.383 | 3848.65 | 8961 | 3478 | 5483 | 8448 | 8448 |
| 20000 | 19.53 | 16 | 4096 | 67428.38 | 3771.10 | -94.41 | 0.111 | 2.943 | 2551.35 | 8458 | 2976 | 5482 | 4864 | 4864 |
| 20000 | 19.53 | 64 | 16384 | 68335.07 | 67928.49 | -0.59 | 0.111 | 0.111 | 0.00 | 5483 | 0 | 5483 | 0 | 0 |
