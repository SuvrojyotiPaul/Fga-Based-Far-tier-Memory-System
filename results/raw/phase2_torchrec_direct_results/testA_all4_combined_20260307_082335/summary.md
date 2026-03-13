# Test A (All 4 Knobs) - Combined Results

- hotset_fraction=1.0
- num_embeddings=32768/65536/131072 (80/160/320MB)
- EBC_NUM_GENERATED_BATCHES=-1
- batch_size=128, num_batches=64, epochs=3
- cap=16MB

- workload=80.00MB: baseline=0.394096152s farmem=0.355764624s delta=-9.726% farmem_res=15.875MB evictions=9 faults_get=9
- workload=160.00MB: baseline=0.416312379s farmem=0.415821218s delta=-0.118% farmem_res=15.871MB evictions=10 faults_get=10
- workload=320.00MB: baseline=0.403583205s farmem=0.409299124s delta=1.416% farmem_res=15.871MB evictions=10 faults_get=10

## Source Runs
- `phase2_torchrec_direct/results/testA_all4_pointwise_80mb_20260307_081411`
- `phase2_torchrec_direct/results/testA_all4_shell_timeout_160mb_20260307_081847`
- `phase2_torchrec_direct/results/testA_all4_shell_timeout_320mb_20260307_082019`
