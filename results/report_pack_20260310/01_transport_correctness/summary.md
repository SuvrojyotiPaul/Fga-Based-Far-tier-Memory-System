# 01 - Transport correctness (FPGA PUT/GET API)

## Goal
Validate host-to-FPGA transport for 4KB page PUT/GET before pager integration.

## What was tested
- API layer: `fm_transport_open/reset/put_page/get_page/close`
- Data path: 4KB page transfer over 512B block-pipe transactions

## Notes
- `source_README.md` documents the expected pass flow and commands.
- `source_test_output.txt` is the latest saved run artifact in this workspace.
- If device permissions/hardware state changes, rerun `./phase2_transport/build/fm_transport_test` to refresh pass evidence.

## Why this matters
All higher-level pager and benchmark results depend on this transport being correct.
