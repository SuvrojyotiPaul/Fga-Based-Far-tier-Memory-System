#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <redis_source_root> [output_binary]"
    echo "Example: $0 ~/redis-7.0.15 ./phase2_redis_direct/bin/redis-server-farmem"
    exit 1
fi

REDIS_SRC_ROOT="$1"
OUT_BIN="${2:-$(pwd)/phase2_redis_direct/bin/redis-server-farmem}"
JOBS="${JOBS:-$(nproc)}"
MALLOC_IMPL="${MALLOC_IMPL:-libc}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIRECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APPLY_PATCH_SCRIPT="$SCRIPT_DIR/apply_allocator_patch.sh"

MAKEFILE="$REDIS_SRC_ROOT/src/Makefile"
REDIS_SRC_DIR="$REDIS_SRC_ROOT/src"
SERVER_BIN="$REDIS_SRC_DIR/redis-server"

if [[ ! -d "$REDIS_SRC_DIR" || ! -f "$MAKEFILE" ]]; then
    echo "ERROR: invalid Redis source root: $REDIS_SRC_ROOT"
    echo "Expected: $REDIS_SRC_ROOT/src/Makefile"
    exit 1
fi

if [[ ! -x "$APPLY_PATCH_SCRIPT" ]]; then
    echo "ERROR: missing patch script: $APPLY_PATCH_SCRIPT"
    exit 1
fi

"$APPLY_PATCH_SCRIPT" "$REDIS_SRC_ROOT"

make -C "$REDIS_SRC_DIR" clean >/dev/null 2>&1 || true
make -C "$REDIS_SRC_DIR" MALLOC="$MALLOC_IMPL" -j"$JOBS"

if [[ ! -x "$SERVER_BIN" ]]; then
    echo "ERROR: build succeeded but redis-server missing: $SERVER_BIN"
    exit 1
fi

mkdir -p "$(dirname "$OUT_BIN")"
cp "$SERVER_BIN" "$OUT_BIN"
chmod +x "$OUT_BIN"

echo "Built farmem scaffold binary: $OUT_BIN"
echo "Quick check: FM_REDIS_DIRECT_ENABLE=1 FM_REDIS_DIRECT_MMAP_THRESHOLD=262144 $OUT_BIN --version"
