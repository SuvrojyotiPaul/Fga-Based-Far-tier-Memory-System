# 02 - Pager correctness (userfaultfd + eviction/refault)

## Goal
Validate missing-page handling and far-memory paging mechanics before app benchmarks.

## What was implemented
- Missing page fault handling via userfaultfd
- GET-from-FPGA or zero-fill on first touch
- Resident cap with FIFO eviction
- Refault correctness after eviction

## Source
- `source_README.md` explains build/run and expected PASS messages.

## Why this matters
This is the core mechanism used later by Redis, Memcached, TorchRec, and GAPBS direct integrations.
