# Fused Hotset Sweep (No Replay)

- Workload: 80MB fused (10 tables x 32768 x 64 x fp32)
- Farmem cap: 16MB
- No replay: EBC_NUM_GENERATED_BATCHES=-1
- Repeats per hotset: 3

- hotset=1.0: delta=4.175% baseline=0.047175800s farmem=0.049145333s farmem_res=15.875MB evictions=16427 faults_get=9
- hotset=0.5: delta=2.655% baseline=0.044204708s farmem=0.045378151s farmem_res=15.875MB evictions=16427 faults_get=9
- hotset=0.25: delta=-6.258% baseline=0.044721502s farmem=0.041922951s farmem_res=15.875MB evictions=16427 faults_get=9
- hotset=0.1: delta=15.959% baseline=0.034554110s farmem=0.040068694s farmem_res=15.875MB evictions=16427 faults_get=9
- hotset=0.05: delta=-9.454% baseline=0.031389345s farmem=0.028421812s farmem_res=15.875MB evictions=16427 faults_get=9
