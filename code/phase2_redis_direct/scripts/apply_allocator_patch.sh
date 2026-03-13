#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <redis_source_root>"
    exit 1
fi

REDIS_SRC_ROOT="$1"
REDIS_SRC_DIR="$REDIS_SRC_ROOT/src"
MAKEFILE="$REDIS_SRC_DIR/Makefile"
ZMALLOC_C="$REDIS_SRC_DIR/zmalloc.c"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIRECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SCAFFOLD_DIR="$DIRECT_DIR/scaffold"

if [[ ! -d "$REDIS_SRC_DIR" || ! -f "$MAKEFILE" || ! -f "$ZMALLOC_C" ]]; then
    echo "ERROR: invalid Redis source root: $REDIS_SRC_ROOT"
    echo "Expected files: src/Makefile and src/zmalloc.c"
    exit 1
fi

cp "$SCAFFOLD_DIR/farmem_alloc.c" "$REDIS_SRC_DIR/farmem_alloc.c"
cp "$SCAFFOLD_DIR/farmem_alloc.h" "$REDIS_SRC_DIR/farmem_alloc.h"

# Remove older append-style injections (they are too late in file order).
sed -i '/^# Phase2 direct farmem allocator$/d' "$MAKEFILE"
sed -i '/^REDIS_SERVER_OBJ+=farmem_alloc\.o$/d' "$MAKEFILE"
sed -i '/^REDIS_CLI_OBJ+=farmem_alloc\.o$/d' "$MAKEFILE"
sed -i '/^REDIS_BENCHMARK_OBJ+=farmem_alloc\.o$/d' "$MAKEFILE"

# Patch object lists in place (before target prerequisites are parsed).
patch_obj_line() {
    local var="$1"
    if ! grep -q "^${var}=.*farmem_alloc\\.o" "$MAKEFILE"; then
        sed -i "s/^${var}=\\(.*\\)$/${var}=\\1 farmem_alloc.o/" "$MAKEFILE"
    fi
}

patch_obj_line "REDIS_SERVER_OBJ"
patch_obj_line "REDIS_CLI_OBJ"
patch_obj_line "REDIS_BENCHMARK_OBJ"

if ! grep -q 'FM_REDIS_DIRECT_BEGIN' "$ZMALLOC_C"; then
    if ! grep -q '#include "zmalloc.h"' "$ZMALLOC_C"; then
        echo "ERROR: could not find #include \"zmalloc.h\" anchor in $ZMALLOC_C"
        exit 1
    fi

    sed -i '/#include "zmalloc.h"/a \
/* FM_REDIS_DIRECT_BEGIN */\
#include "farmem_alloc.h"\
#ifdef HAVE_MALLOC_SIZE\
#undef zmalloc_size\
#define zmalloc_size(p) farmem_usable_size((p))\
#endif\
#define malloc(sz) farmem_malloc((sz))\
#define calloc(n,sz) farmem_calloc((n),(sz))\
#define realloc(p,sz) farmem_realloc((p),(sz))\
#define free(p) farmem_free((p))\
/* FM_REDIS_DIRECT_END */' "$ZMALLOC_C"
else
    if ! grep -q '#define zmalloc_size(p) farmem_usable_size((p))' "$ZMALLOC_C"; then
        perl -0pi -e 's@#include "farmem_alloc.h"\\n@#include "farmem_alloc.h"\\n#ifdef HAVE_MALLOC_SIZE\\n#undef zmalloc_size\\n#define zmalloc_size(p) farmem_usable_size((p))\\n#endif\\n@' "$ZMALLOC_C"
    fi
fi

echo "Applied farmem allocator patch to: $REDIS_SRC_ROOT"
