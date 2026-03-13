#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ROOT_SAFE="/tmp/memory_project"
WORK_DIR_REAL="$ROOT_DIR/phase2_memcached_direct"
WORK_DIR_SAFE="$ROOT_SAFE/phase2_memcached_direct"
SRC_DIR="$WORK_DIR_SAFE/src"
BUILD_DIR="$WORK_DIR_SAFE/build"
BIN_DIR="$WORK_DIR_SAFE/bin"
MEMCACHED_VER="${MEMCACHED_VER:-1.6.24}"
TARBALL="$SRC_DIR/memcached-$MEMCACHED_VER.tar.gz"
UPSTREAM_SRC="$SRC_DIR/memcached-$MEMCACHED_VER"
BASE_SRC="$BUILD_DIR/memcached-baseline-src"
FARM_SRC="$BUILD_DIR/memcached-farmem-src"
FARM_LIB_DIR="$ROOT_SAFE/phase2_torchrec_direct/build"
FARM_HEADER="$ROOT_SAFE/phase2_redis_direct/scaffold/farmem_alloc.h"

ln -sfn "$ROOT_DIR" "$ROOT_SAFE"
mkdir -p "$SRC_DIR" "$BUILD_DIR" "$BIN_DIR"

if [[ ! -d "$UPSTREAM_SRC" ]]; then
  if [[ ! -f "$TARBALL" ]]; then
    curl -fL -o "$TARBALL" "https://memcached.org/files/memcached-$MEMCACHED_VER.tar.gz"
  fi
  tar -xzf "$TARBALL" -C "$SRC_DIR"
fi

# Baseline binary
rm -rf "$BASE_SRC"
cp -a "$UPSTREAM_SRC" "$BASE_SRC"
(
  cd "$BASE_SRC"
  CCACHE_DISABLE=1 CC=gcc ./configure
  CCACHE_DISABLE=1 make -j"$(nproc)"
)
cp -f "$BASE_SRC/memcached" "$BIN_DIR/memcached-baseline"

# Farmem-direct binary
rm -rf "$FARM_SRC"
cp -a "$UPSTREAM_SRC" "$FARM_SRC"
(
  cd "$FARM_SRC"
  cp -f "$FARM_HEADER" ./farmem_alloc.h
  perl -0777 -i -pe 's@#include <pthread.h>\n\n//#define DEBUG_SLAB_MOVER@#include <pthread.h>\n#ifdef MEMCACHED_FARMEM_DIRECT\n#include "farmem_alloc.h"\nstatic int mc_farmem_direct_enabled = -1;\nstatic int mc_farmem_is_enabled(void) {\n    if (mc_farmem_direct_enabled == -1) {\n        const char *s = getenv("FM_MEMCACHED_DIRECT_ENABLE");\n        if (s == NULL || *s == 0) {\n            mc_farmem_direct_enabled = 1;\n        } else {\n            mc_farmem_direct_enabled = (atoi(s) != 0) ? 1 : 0;\n        }\n    }\n    return mc_farmem_direct_enabled;\n}\n#endif\n\n//#define DEBUG_SLAB_MOVER@s' slabs.c
  perl -0777 -i -pe 's@if \(mem_base == NULL\) \{\n        /\* We are not using a preallocated large memory chunk \*/\n        ret = malloc\(size\);\n    \} else \{@if (mem_base == NULL) {\n        /* We are not using a preallocated large memory chunk */\n#ifdef MEMCACHED_FARMEM_DIRECT\n        if (mc_farmem_is_enabled()) {\n            ret = farmem_malloc(size);\n            if (ret == NULL) {\n                ret = malloc(size);\n            }\n        } else {\n            ret = malloc(size);\n        }\n#else\n        ret = malloc(size);\n#endif\n    } else {@s' slabs.c
  perl -0777 -i -pe 's@mem_malloced \+= size;@if (ret != NULL) {\n        mem_malloced += size;\n    }@s' slabs.c
  perl -0777 -i -pe 's@while \(mem_malloced > mem_limit &&\n            \(p = get_page_from_global_pool\(\)\) != NULL\) \{\n        free\(p\);\n        mem_malloced -= settings.slab_page_size;\n    \}@while (mem_malloced > mem_limit &&\n            (p = get_page_from_global_pool()) != NULL) {\n#ifdef MEMCACHED_FARMEM_DIRECT\n        if (mc_farmem_is_enabled()) {\n            farmem_free(p);\n        } else {\n            free(p);\n        }\n#else\n        free(p);\n#endif\n        mem_malloced -= settings.slab_page_size;\n    }@s' slabs.c
  CPPFLAGS="-DMEMCACHED_FARMEM_DIRECT=1 -I$ROOT_SAFE/phase2_redis_direct/scaffold" \
  LDFLAGS="-L$FARM_LIB_DIR" \
  LIBS="-lfarmem_alloc_direct -ldl -lpthread" \
  CCACHE_DISABLE=1 CC=gcc ./configure
  CCACHE_DISABLE=1 make -j"$(nproc)"
)
cp -f "$FARM_SRC/memcached" "$BIN_DIR/memcached-farmem"

echo "baseline_bin=$BIN_DIR/memcached-baseline"
echo "farmem_bin=$BIN_DIR/memcached-farmem"
