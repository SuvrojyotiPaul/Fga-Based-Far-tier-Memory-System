# Phase 2 Pager Prototypes

This folder now has two pager prototypes:

- `uffd_hello_pager` (Phase 2.1): missing-page faults resolved with `UFFDIO_ZEROPAGE`
- `uffd_get_pager` (Phase 2.4 minimal): on fault, compute `page_id`; if page is in FPGA do `GET + UFFDIO_COPY`, else do `UFFDIO_ZEROPAGE`, with a fixed DRAM resident cap and FIFO eviction (`PUT` + `MADV_DONTNEED`)

Both executables reserve an arena with `mmap()`, register it with `userfaultfd`, and run a fault-handler thread.

The richer/extended variant is kept at:

- `src/uffd_hello_pager_extended.cpp`

See `ADDITIONAL_FEATURES.md` for the parked extras we can re-enable later.

## Build

```bash
cd "/home/paul/Memory project/phase2_pager"
cmake -S . -B build -DCMAKE_CXX_COMPILER=/usr/bin/g++
cmake --build build -j
```

## Run

Phase 2.1 hello pager:

```bash
./build/uffd_hello_pager
```

Expected success output ends with:

```text
PASS: missing-page faults handled with UFFDIO_ZEROPAGE
```

Phase 2.4 minimal pager (requires FPGA connected + correct bitfile loaded):

```bash
./build/uffd_get_pager
```

Expected success output ends with:

```text
PASS: Phase 2.4 minimal resident-cap eviction + refault correctness works
```

## Common setup issue

If `userfaultfd` returns `Operation not permitted`, enable unprivileged userfaultfd:

```bash
sudo sysctl vm.unprivileged_userfaultfd=1
```

If `uffd_get_pager` fails at `fm_transport_open`, verify:

- FrontPanel 24.04 package exists at `FrontPanel-Ubuntu24.04LTS-x64-5.3.6`
- FPGA is connected and opened by FrontPanel
- correct bitfile is loaded (FrontPanel enabled)
