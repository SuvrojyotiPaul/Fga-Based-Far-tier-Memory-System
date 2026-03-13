# Fused Workload Scaling + Cap Sweep

## Requested studies
- Scale fused workload with fixed cap=16MB: 80MB, 160MB, 320MB
- Sweep cap on 80MB fused workload: 16MB, 32MB, 64MB

## Result file
- `phase2_torchrec_direct/results/fused_scale_cap_sweep_20260306/results.csv`

## Scale with cap=16MB
- workload=80.00MB cap=16MB delta=-24.402% baseline_res=80.039MB farmem_res=15.875MB evictions=16427
- workload=160.00MB cap=16MB delta=-28.507% baseline_res=160.039MB farmem_res=15.871MB evictions=36956
- workload=320.00MB cap=16MB delta=34.151% baseline_res=320.039MB farmem_res=15.871MB evictions=77938

## Cap sweep at 80MB
- cap=16MB delta=-25.315% farmem_res=15.875MB evictions=16427
- cap=32MB delta=-24.929% farmem_res=31.883MB evictions=12329
- cap=64MB delta=-13.565% farmem_res=63.898MB evictions=4133
