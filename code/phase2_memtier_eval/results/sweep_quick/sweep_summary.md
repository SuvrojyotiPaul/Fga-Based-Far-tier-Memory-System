# Memtier Baseline vs Farmem Sweep

Settings: value=1024B, run_test_time=30s

| Keys | Cap MB | Load Ops/s Base | Load Ops/s Farmem | Load Delta % | Run Ops/s Base | Run Ops/s Farmem | Run Delta % | Run p99 ms Base | Run p99 ms Farmem | Run p99 Delta % |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 80000 | 8 | 73759.22 | 73303.76 | -0.62 | 168683.35 | 153948.10 | -8.74 | 7.135 | 8.447 | 18.39 |
| 80000 | 16 | 73841.50 | 67577.26 | -8.48 | 168193.06 | 153970.82 | -8.46 | 7.167 | 8.127 | 13.39 |
| 80000 | 32 | 74087.88 | 73197.12 | -1.20 | 168218.50 | 157521.36 | -6.36 | 7.071 | 7.967 | 12.67 |
