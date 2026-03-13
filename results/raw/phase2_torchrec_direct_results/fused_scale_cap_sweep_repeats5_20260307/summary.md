# Fused Workload Scaling + Cap Sweep

## Requested studies
- Scale fused workload with fixed cap=16MB: 80MB, 160MB, 320MB
- Sweep cap on 80MB fused workload: 16MB, 32MB, 64MB
- Repeats per point: 5 (median values reported)

## Result file
- `phase2_torchrec_direct/results/fused_scale_cap_sweep_repeats5_20260307/results.csv`

## Scale with cap=16MB
- workload=80.00MB cap=16MB delta=10.093% baseline_res=80.039MB farmem_res=80.039MB evictions=0
- workload=160.00MB cap=16MB delta=-11.527% baseline_res=160.039MB farmem_res=160.039MB evictions=0
- workload=320.00MB cap=16MB delta=2.393% baseline_res=320.039MB farmem_res=320.039MB evictions=0

## Cap sweep at 80MB
- cap=16MB delta=4.356% farmem_res=80.039MB evictions=0
- cap=32MB delta=4.226% farmem_res=80.039MB evictions=0
- cap=64MB delta=3.430% farmem_res=80.039MB evictions=0
