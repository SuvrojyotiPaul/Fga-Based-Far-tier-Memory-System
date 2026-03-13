# Test A: Capacity Scaling Under Reuse (Fused Path)

- cap=16MB
- sizes=80MB,160MB,320MB
- hotset_fraction=0.1
- EBC_NUM_GENERATED_BATCHES=-1 (no replay)
- epochs=1
- repeats=3 (median reported)

- workload=80.00MB: delta=-11.898% baseline=0.038159308s farmem=0.033619161s baseline_res=80.039MB farmem_res=15.875MB evictions=9
- workload=160.00MB: delta=0.901% baseline=0.041114092s farmem=0.041484524s baseline_res=160.039MB farmem_res=15.871MB evictions=10
- workload=320.00MB: delta=21.878% baseline=0.046340379s farmem=0.056478883s baseline_res=320.039MB farmem_res=15.871MB evictions=10
