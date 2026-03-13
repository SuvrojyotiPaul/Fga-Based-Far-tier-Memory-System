# Fused Workload Scaling + Cap Sweep

## Requested studies
- Scale fused workload with fixed cap=16MB: 80MB, 160MB, 320MB
- Repeats per point: 5 (median values reported)

## Result file
- `phase2_torchrec_direct/results/fused_test1_repeats5_fpga_20260307/results.csv`

## Scale with cap=16MB
- workload=80.00MB cap=16MB delta=4.441% baseline_res=80.039MB farmem_res=15.875MB evictions=16427
- workload=160.00MB cap=16MB delta=5.176% baseline_res=160.039MB farmem_res=15.871MB evictions=36953
- workload=320.00MB cap=16MB delta=4.225% baseline_res=320.039MB farmem_res=15.871MB evictions=77938
