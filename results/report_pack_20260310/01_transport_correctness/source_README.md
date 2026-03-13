# Phase 2 Transport (C++)

This folder contains the Phase 2 transport layer for FPGA-backed page PUT/GET.

## API

Header: `include/fm_transport.h`

- `fm_transport_open()`
- `fm_transport_reset()`
- `fm_transport_put_page()` for 4KB page PUT
- `fm_transport_get_page()` for 4KB page GET
- `fm_transport_close()`

The default protocol matches your phase 1b wiring:

- `WireIn 0x00` control (reset bit 2)
- `WireIn 0x01` page id
- `WireIn 0x02` command word (`go/opcode/len_blocks`)
- `BlockPipeIn 0x80` write
- `BlockPipeOut 0xA0` read
- `op_put=1`, `op_get=2`
- `page=4096`, `block=512`

Transport size policy:

- 4KB pages only
- 512B block transfers only
- `put_page/get_page` always move exactly 8 blocks per page

## Build

```bash
cd "/home/paul/Memory project/phase2_transport"
cmake -S . -B build
cmake --build build -j
```

## Run Test

```bash
cd "/home/paul/Memory project/phase2_transport"
./build/fm_transport_test
```

Optional page id argument:

```bash
./build/fm_transport_test 0x10
```

Sequential multi-page stress:

```bash
./build/fm_transport_test --pages 256
```

Random PUT/GET stress over a page space:

```bash
./build/fm_transport_test --pages 256 --random 10000 --seed 12345
```
