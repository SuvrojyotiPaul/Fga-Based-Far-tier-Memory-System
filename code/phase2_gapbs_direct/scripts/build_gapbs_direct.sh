#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GAPBS_DIR="$ROOT_DIR/phase2_gapbs_direct/gapbs-src"
BUILD_DIR="$ROOT_DIR/phase2_gapbs_direct/build"
BASE_BIN_DIR="$BUILD_DIR/baseline"
FARM_BIN_DIR="$BUILD_DIR/farmem"
FARM_SRC_DIR="$BUILD_DIR/farmem-src"

ALLOC_INCLUDE_DIR="$ROOT_DIR/phase2_redis_direct/scaffold"
ALLOC_LIB_DIR="$ROOT_DIR/phase2_torchrec_direct/build"
ALLOC_LIB="$ALLOC_LIB_DIR/libfarmem_alloc_direct.so"
CPP_SHIM_HEADER="$ROOT_DIR/phase2_gapbs_direct/scaffold/farmem_alloc_cpp.h"

if [[ ! -f "$GAPBS_DIR/Makefile" ]]; then
  echo "GAPBS source missing, cloning..."
  mkdir -p "$ROOT_DIR/phase2_gapbs_direct"
  git clone --depth 1 https://github.com/sbeamer/gapbs.git "$GAPBS_DIR"
fi

"$ROOT_DIR/phase2_torchrec_direct/scripts/build_direct_lib.sh"
if [[ ! -f "$ALLOC_LIB" ]]; then
  echo "ERROR: missing farmem direct library: $ALLOC_LIB"
  exit 1
fi

mkdir -p "$BASE_BIN_DIR" "$FARM_BIN_DIR"

CXX="${CXX:-g++}"
CXX_FLAGS=(-std=c++11 -O3 -Wall)
GAPBS_USE_OMP="${GAPBS_USE_OMP:-0}"
if [[ "$GAPBS_USE_OMP" == "1" ]]; then
  CXX_FLAGS+=(-fopenmp)
fi

echo "[1/3] building GAPBS baseline binaries"
"$CXX" "${CXX_FLAGS[@]}" "$GAPBS_DIR/src/bfs.cc" -o "$BASE_BIN_DIR/bfs"
"$CXX" "${CXX_FLAGS[@]}" "$GAPBS_DIR/src/pr.cc" -o "$BASE_BIN_DIR/pr"

echo "[2/3] preparing GAPBS farmem source copy"
rm -rf "$FARM_SRC_DIR"
cp -a "$GAPBS_DIR" "$FARM_SRC_DIR"

python3 - "$FARM_SRC_DIR/src" <<'PY'
import sys
from pathlib import Path

src = Path(sys.argv[1])

patches = {
    "pvector.h": [
        ("start_ = new T_[num_elements];", "start_ = gapbs_farmem_alloc_array<T_>(num_elements);"),
        ("delete[] start_;", "gapbs_farmem_free_array(start_);"),
        ("T_ *new_range = new T_[num_elements];", "T_ *new_range = gapbs_farmem_alloc_array<T_>(num_elements);"),
    ],
    "sliding_queue.h": [
        ("shared = new T[shared_size];", "shared = gapbs_farmem_alloc_array<T>(shared_size);"),
        ("delete[] shared;", "gapbs_farmem_free_array(shared);"),
        ("local_queue = new T[local_size];", "local_queue = gapbs_farmem_alloc_array<T>(local_size);"),
        ("delete[] local_queue;", "gapbs_farmem_free_array(local_queue);"),
    ],
    "bitmap.h": [
        ("start_ = new uint64_t[num_words];", "start_ = gapbs_farmem_alloc_array<uint64_t>(num_words);"),
        ("delete[] start_;", "gapbs_farmem_free_array(start_);"),
    ],
    "graph.h": [
        ("delete[] out_index_;", "gapbs_farmem_free_array(out_index_);"),
        ("delete[] out_neighbors_;", "gapbs_farmem_free_array(out_neighbors_);"),
        ("delete[] in_index_;", "gapbs_farmem_free_array(in_index_);"),
        ("delete[] in_neighbors_;", "gapbs_farmem_free_array(in_neighbors_);"),
        ("DestID_** index = new DestID_*[length];", "DestID_** index = gapbs_farmem_alloc_array<DestID_*>(length);"),
    ],
    "reader.h": [
        ("inv_neighs = new DestID_[num_edges];", "inv_neighs = gapbs_farmem_alloc_array<DestID_>(num_edges);"),
        ("    neighs = new DestID_[num_edges];", "    neighs = gapbs_farmem_alloc_array<DestID_>(num_edges);"),
    ],
    "builder.h": [
        ("*sq_neighs = new DestID_[sq_offsets[g.num_nodes()]];",
         "*sq_neighs = gapbs_farmem_alloc_array<DestID_>(sq_offsets[g.num_nodes()]);"),
        ("*inv_neighs = new DestID_[inoffsets[num_nodes_]];",
         "*inv_neighs = gapbs_farmem_alloc_array<DestID_>(inoffsets[num_nodes_]);"),
        ("*neighs = new DestID_[offsets[num_nodes_]];",
         "*neighs = gapbs_farmem_alloc_array<DestID_>(offsets[num_nodes_]);"),
        ("DestID_* neighs = new DestID_[offsets[g.num_nodes()]];",
         "DestID_* neighs = gapbs_farmem_alloc_array<DestID_>(offsets[g.num_nodes()]);"),
        ("std::realloc(", "farmem_realloc("),
    ],
}

for rel, reps in patches.items():
    p = src / rel
    txt = p.read_text(encoding="utf-8")
    for old, new in reps:
        if old not in txt:
            raise SystemExit(f"missing patch token in {rel}: {old}")
        txt = txt.replace(old, new)
    p.write_text(txt, encoding="utf-8")
PY

echo "[3/3] building GAPBS farmem binaries"
FARM_LINK_FLAGS=(-L"$ALLOC_LIB_DIR" "-Wl,-rpath,$ALLOC_LIB_DIR" -lfarmem_alloc_direct -ldl -lpthread)
"$CXX" "${CXX_FLAGS[@]}" -I"$ALLOC_INCLUDE_DIR" \
  -include "$CPP_SHIM_HEADER" \
  "$FARM_SRC_DIR/src/bfs.cc" -o "$FARM_BIN_DIR/bfs" "${FARM_LINK_FLAGS[@]}"
"$CXX" "${CXX_FLAGS[@]}" -I"$ALLOC_INCLUDE_DIR" \
  -include "$CPP_SHIM_HEADER" \
  "$FARM_SRC_DIR/src/pr.cc" -o "$FARM_BIN_DIR/pr" "${FARM_LINK_FLAGS[@]}"

echo "baseline_binaries=$BASE_BIN_DIR"
echo "farmem_binaries=$FARM_BIN_DIR"
