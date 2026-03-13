# Additional Features Parked For Later

You asked to start with the minimum Phase 2.1 version first and extend only when requested.

The previous richer implementation has been kept at:

- `phase2_pager/src/uffd_hello_pager_extended.cpp`

Extra features in that extended version (not in current minimal file):

1. CLI options:
   - `--arena-mb`
   - `--touch-pages`
   - `--mode zeropage|copy`
   - `--seed`
2. `UFFDIO_COPY` mode with deterministic page pattern fill.
3. Pattern verification for copy mode.
4. Separate counters:
   - total faults
   - zeropage resolutions
   - copy resolutions
5. Final checksum output and richer diagnostics.

Current minimal file:

- `phase2_pager/src/uffd_hello_pager.cpp`

It does only the Phase 2.1 core:

- `mmap` arena
- register missing-page faults via `userfaultfd`
- fault handler thread
- resolve with `UFFDIO_ZEROPAGE`
- simple read/write validation
