# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=10s, arena=512MB, threshold=768B

| Keys | Dataset MiB | Cap MB | Cap Pages | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 Base | Run p99 Farmem | Run p99 Delta % | Faults | GET Faults | Zero Faults | Evictions | PUTs |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 20000 | 19.53 | 4 | 1024 | 67673.63 | 1470.67 | -97.83 | 0.111 | 9.215 | 8201.80 | 8992 | 3509 | 5483 | 8033 | 8033 |
| 20000 | 19.53 | 16 | 4096 | 67821.03 | 5222.52 | -92.30 | 0.119 | 6.047 | 4981.51 | 8780 | 3298 | 5482 | 4749 | 4749 |
| 20000 | 19.53 | 64 | 16384 | 67751.36 | 67762.57 | 0.02 | 0.111 | 0.111 | 0.00 | 5482 | 0 | 5482 | 0 | 0 |
