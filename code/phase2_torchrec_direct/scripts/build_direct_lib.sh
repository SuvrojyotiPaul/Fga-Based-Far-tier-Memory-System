#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD_DIR="$ROOT_DIR/phase2_torchrec_direct/build"

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"

CC="${CC:-/usr/bin/gcc}" CXX="${CXX:-/usr/bin/g++}" cmake ..
cmake --build . -j"$(nproc)"

echo "Built: $BUILD_DIR/libfarmem_alloc_direct.so"
