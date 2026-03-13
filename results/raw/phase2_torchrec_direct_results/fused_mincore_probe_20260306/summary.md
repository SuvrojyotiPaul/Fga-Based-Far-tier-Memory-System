# Fused 80MB mincore residency probe (baseline vs farmem)

## Workload
- num_tables=10
- num_embeddings=32768
- embedding_dim=64
- raw_weight_bytes=83886080 (80.039 MiB mapped)
- farmem cap=16 MiB (4096 pages), high watermark observed=4064 pages

## mincore results
| Mode | resident_pages | resident_mib | total_pages_in_weight_ranges | resident_fraction |
|---|---:|---:|---:|---:|
| baseline | 20490 | 80.039 | 20490 | 1.000000 |
| farmem | 4064 | 15.875 | 20490 | 0.198341 |

## Key takeaway
- Baseline keeps essentially all embedding pages resident (~80 MiB).
- Farmem keeps only ~15.875 MiB resident for this 80 MiB region, matching the 16 MiB cap behavior.

## Source files
- `phase2_torchrec_direct/results/fused_mincore_probe_20260306/baseline.jsonl`
- `phase2_torchrec_direct/results/fused_mincore_probe_20260306/farmem.jsonl`
- `phase2_torchrec_direct/results/fused_mincore_probe_20260306/farmem.stderr`
