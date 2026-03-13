#include "farmem_alloc.h"
#include "fmacros.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/userfaultfd.h>
#include <malloc.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

enum {
    FARMEM_TYPE_LIBC = 1,
    FARMEM_TYPE_ARENA = 2,
    FARMEM_TYPE_FREED = 3
};

enum {
    PAGE_ABSENT = 0,
    PAGE_IN_FPGA = 1,
    PAGE_RESIDENT = 2,
    PAGE_LOADING = 3
};

enum {
    FM_PAGE_BYTES = 4096,
    FM_BLOCK_BYTES = 512,
    FM_BLOCKS_PER_PAGE = FM_PAGE_BYTES / FM_BLOCK_BYTES,
    FM_WI_CONTROL = 0x00,
    FM_WI_PAGEID = 0x01,
    FM_WI_CMD = 0x02,
    FM_WI_GET_PAGEID = 0x03,
    FM_WI_GET_CMD = 0x04,
    FM_PI_WRITE = 0x80,
    FM_PO_READ = 0xA0,
    FM_OP_PUT = 1,
    FM_OP_GET = 2,
    OK_NO_ERROR = 0,
    OK_TIMEOUT = -2
};

typedef void* okFrontPanel_HANDLE;
typedef int Bool;

typedef okFrontPanel_HANDLE (*ok_fn_Construct)(void);
typedef void (*ok_fn_Destruct)(okFrontPanel_HANDLE);
typedef int (*ok_fn_OpenBySerial)(okFrontPanel_HANDLE, const char*);
typedef Bool (*ok_fn_IsFrontPanelEnabled)(okFrontPanel_HANDLE);
typedef void (*ok_fn_EnableAsynchronousTransfers)(okFrontPanel_HANDLE, Bool);
typedef void (*ok_fn_SetTimeout)(okFrontPanel_HANDLE, int);
typedef int (*ok_fn_SetWireInValue)(okFrontPanel_HANDLE, int, unsigned long, unsigned long);
typedef int (*ok_fn_UpdateWireIns)(okFrontPanel_HANDLE);
typedef long (*ok_fn_WriteToBlockPipeIn)(okFrontPanel_HANDLE, int, int, long, const unsigned char*);
typedef long (*ok_fn_ReadFromBlockPipeOut)(okFrontPanel_HANDLE, int, int, long, unsigned char*);
typedef const char* (*ok_fn_GetLastErrorMessage)(okFrontPanel_HANDLE);

typedef struct fp_transport {
    void* so;
    okFrontPanel_HANDLE dev;

    ok_fn_Construct Construct;
    ok_fn_Destruct Destruct;
    ok_fn_OpenBySerial OpenBySerial;
    ok_fn_IsFrontPanelEnabled IsFrontPanelEnabled;
    ok_fn_EnableAsynchronousTransfers EnableAsynchronousTransfers;
    ok_fn_SetTimeout SetTimeout;
    ok_fn_SetWireInValue SetWireInValue;
    ok_fn_UpdateWireIns UpdateWireIns;
    ok_fn_WriteToBlockPipeIn WriteToBlockPipeIn;
    ok_fn_ReadFromBlockPipeOut ReadFromBlockPipeOut;
    ok_fn_GetLastErrorMessage GetLastErrorMessage;

    uint32_t read_timeout_ms;
    uint32_t reset_pulse_ms;
    int ready;
    char last_error[256];
} fp_transport_t;

typedef struct farmem_hdr {
    uint64_t magic;
    uint32_t type;
    uint32_t reserved;
    size_t requested;
    size_t block_size;
    size_t next_free_off;
} farmem_hdr_t;

typedef struct farmem_runtime {
    pthread_once_t once;
    int initialized;
    int enabled;

    size_t threshold_bytes;
    size_t page_size;

    uint8_t* arena;
    size_t arena_len;
    size_t arena_pages;
    size_t alloc_next;

    size_t resident_cap_pages;

    int uffd;
    pthread_t handler_thread;
    pthread_t evictor_thread;
    int handler_started;
    int evictor_started;
    int stop;
    int handler_failed;

    pthread_mutex_t alloc_mu;
    pthread_mutex_t state_mu;
    pthread_mutex_t io_mu;
    pthread_cond_t evict_cv;

    uint8_t* page_state;
    uint8_t* page_dirty;
    uint8_t* page_backed;

    uint32_t* fifo_ids;
    size_t fifo_cap;
    size_t fifo_head;
    size_t fifo_tail;
    size_t resident_count;
    size_t resident_reserve_pages;
    size_t resident_high_watermark;
    size_t prefetch_pages;

    size_t free_head_off;

    int use_fpga_io;
    int writeprotect_enabled;
    fp_transport_t fp;

    uint64_t faults_total;
    uint64_t faults_get;
    uint64_t faults_zero;
    uint64_t faults_wp;
    uint64_t evictions;
    uint64_t puts;
    uint64_t bytes_get;
    uint64_t bytes_put;
    uint64_t prefetched_pages;
} farmem_runtime_t;

static const uint64_t k_farmem_magic = 0x464d41524d454d42ull; /* FMAREMB */
static const size_t k_invalid_off = (size_t)-1;

static farmem_runtime_t g_rt = {
    .once = PTHREAD_ONCE_INIT,
    .initialized = 0,
    .enabled = 0,
    .threshold_bytes = 1024,
    .page_size = FM_PAGE_BYTES,
    .arena = NULL,
    .arena_len = 0,
    .arena_pages = 0,
    .alloc_next = 0,
    .resident_cap_pages = 0,
    .uffd = -1,
    .handler_started = 0,
    .evictor_started = 0,
    .stop = 0,
    .handler_failed = 0,
    .alloc_mu = PTHREAD_MUTEX_INITIALIZER,
    .state_mu = PTHREAD_MUTEX_INITIALIZER,
    .io_mu = PTHREAD_MUTEX_INITIALIZER,
    .evict_cv = PTHREAD_COND_INITIALIZER,
    .page_state = NULL,
    .page_dirty = NULL,
    .page_backed = NULL,
    .fifo_ids = NULL,
    .fifo_cap = 0,
    .fifo_head = 0,
    .fifo_tail = 0,
    .resident_count = 0,
    .resident_reserve_pages = 0,
    .resident_high_watermark = 0,
    .prefetch_pages = 4,
    .free_head_off = (size_t)-1,
    .use_fpga_io = 1,
    .writeprotect_enabled = 0,
    .fp = {0},
    .faults_total = 0,
    .faults_get = 0,
    .faults_zero = 0,
    .faults_wp = 0,
    .evictions = 0,
    .puts = 0,
    .bytes_get = 0,
    .bytes_put = 0,
    .prefetched_pages = 0,
};

static size_t align_up(size_t v, size_t a) {
    if (a == 0) {
        return v;
    }
    return ((v + a - 1) / a) * a;
}

static size_t read_env_size(const char* name, size_t def, size_t minv, size_t maxv) {
    const char* s = getenv(name);
    if (s == NULL || *s == '\0') {
        return def;
    }
    char* end = NULL;
    unsigned long long v = strtoull(s, &end, 0);
    if (end == s || *end != '\0') {
        return def;
    }
    size_t out = (size_t)v;
    if (out < minv) {
        out = minv;
    }
    if (out > maxv) {
        out = maxv;
    }
    return out;
}

static int read_env_bool(const char* name, int def) {
    const char* s = getenv(name);
    if (s == NULL || *s == '\0') {
        return def;
    }
    if (!strcmp(s, "1") || !strcmp(s, "true") || !strcmp(s, "TRUE") || !strcmp(s, "yes") ||
        !strcmp(s, "YES")) {
        return 1;
    }
    if (!strcmp(s, "0") || !strcmp(s, "false") || !strcmp(s, "FALSE") || !strcmp(s, "no") ||
        !strcmp(s, "NO")) {
        return 0;
    }
    return def;
}

static void farmem_log(const char* msg) {
    if (msg != NULL) {
        (void)!write(STDERR_FILENO, msg, strlen(msg));
    }
}

static void mark_handler_failed(const char* where) {
    char msg[512];
    int n = snprintf(
        msg,
        sizeof(msg),
        "[farmem_direct] handler_failed at %s (errno=%d: %s, fp_error=\"%s\")\n",
        (where != NULL) ? where : "unknown",
        errno,
        strerror(errno),
        g_rt.fp.last_error
    );
    if (n > 0) {
        (void)!write(STDERR_FILENO, msg, (size_t)n);
    }
    g_rt.handler_failed = 1;
}

static void fp_set_error(fp_transport_t* fp, const char* msg) {
    if (fp == NULL) {
        return;
    }
    if (msg == NULL) {
        fp->last_error[0] = '\0';
        return;
    }
    snprintf(fp->last_error, sizeof(fp->last_error), "%s", msg);
}

static void fp_set_error_with_detail(fp_transport_t* fp, const char* prefix, int code) {
    const char* detail = NULL;
    if (fp != NULL && fp->GetLastErrorMessage != NULL && fp->dev != NULL) {
        detail = fp->GetLastErrorMessage(fp->dev);
    }
    if (detail != NULL && *detail != '\0') {
        snprintf(fp->last_error, sizeof(fp->last_error), "%s (rc=%d): %s", prefix, code, detail);
    } else {
        snprintf(fp->last_error, sizeof(fp->last_error), "%s (rc=%d)", prefix, code);
    }
}

static uint32_t fp_make_cmd_word(uint32_t go, uint32_t opcode, uint32_t len_blocks) {
    return (go & 1u) | ((opcode & 0x3u) << 1u) | ((len_blocks & 0xffffu) << 3u);
}

static int fp_load_syms(fp_transport_t* fp) {
#define FP_LOAD_SYM(name)                                                                      \
    do {                                                                                        \
        fp->name = (ok_fn_##name)dlsym(fp->so, "okFrontPanel_" #name);                       \
        if (fp->name == NULL) {                                                                 \
            fp_set_error(fp, "missing symbol: okFrontPanel_" #name);                         \
            return 0;                                                                           \
        }                                                                                       \
    } while (0)

    FP_LOAD_SYM(Construct);
    FP_LOAD_SYM(Destruct);
    FP_LOAD_SYM(OpenBySerial);
    FP_LOAD_SYM(IsFrontPanelEnabled);
    FP_LOAD_SYM(EnableAsynchronousTransfers);
    FP_LOAD_SYM(SetTimeout);
    FP_LOAD_SYM(SetWireInValue);
    FP_LOAD_SYM(UpdateWireIns);
    FP_LOAD_SYM(WriteToBlockPipeIn);
    FP_LOAD_SYM(ReadFromBlockPipeOut);
    FP_LOAD_SYM(GetLastErrorMessage);

#undef FP_LOAD_SYM
    return 1;
}

static int fp_open_device(fp_transport_t* fp) {
    const char* explicit_lib = getenv("FM_FP_LIB_PATH");
    const char* lib_name = (explicit_lib != NULL && *explicit_lib != '\0') ? explicit_lib : "libokFrontPanel.so";

    fp->so = dlopen(lib_name, RTLD_NOW | RTLD_LOCAL);
    if (fp->so == NULL) {
        fp_set_error(fp, dlerror());
        return 0;
    }

    if (!fp_load_syms(fp)) {
        dlclose(fp->so);
        fp->so = NULL;
        return 0;
    }

    fp->dev = fp->Construct();
    if (fp->dev == NULL) {
        fp_set_error(fp, "okFrontPanel_Construct failed");
        dlclose(fp->so);
        fp->so = NULL;
        return 0;
    }

    const char* serial = getenv("FM_FP_SERIAL");
    if (serial == NULL) {
        serial = "";
    }

    int rc = fp->OpenBySerial(fp->dev, serial);
    if (rc != OK_NO_ERROR) {
        fp_set_error_with_detail(fp, "okFrontPanel_OpenBySerial failed", rc);
        fp->Destruct(fp->dev);
        fp->dev = NULL;
        dlclose(fp->so);
        fp->so = NULL;
        return 0;
    }

    if (!fp->IsFrontPanelEnabled(fp->dev)) {
        fp_set_error(fp, "FrontPanel not enabled on device");
        fp->Destruct(fp->dev);
        fp->dev = NULL;
        dlclose(fp->so);
        fp->so = NULL;
        return 0;
    }

    fp->EnableAsynchronousTransfers(fp->dev, 0);
    fp->SetTimeout(fp->dev, (int)fp->read_timeout_ms);
    fp->ready = 1;
    fp_set_error(fp, "");
    return 1;
}

static void fp_close_device(fp_transport_t* fp) {
    if (fp == NULL) {
        return;
    }
    fp->ready = 0;
    if (fp->dev != NULL && fp->Destruct != NULL) {
        fp->Destruct(fp->dev);
        fp->dev = NULL;
    }
    if (fp->so != NULL) {
        dlclose(fp->so);
        fp->so = NULL;
    }
}

static int fp_set_wire_update(fp_transport_t* fp, int ep, uint32_t value, uint32_t mask) {
    int rc = fp->SetWireInValue(fp->dev, ep, (unsigned long)value, (unsigned long)mask);
    if (rc != OK_NO_ERROR) {
        fp_set_error_with_detail(fp, "okFrontPanel_SetWireInValue failed", rc);
        return 0;
    }
    rc = fp->UpdateWireIns(fp->dev);
    if (rc != OK_NO_ERROR) {
        fp_set_error_with_detail(fp, "okFrontPanel_UpdateWireIns failed", rc);
        return 0;
    }
    return 1;
}

static void fp_sleep_ms(uint32_t ms) {
    struct timespec ts;
    ts.tv_sec = (time_t)(ms / 1000u);
    ts.tv_nsec = (long)((ms % 1000u) * 1000000u);
    while (nanosleep(&ts, &ts) != 0 && errno == EINTR) {
    }
}

static int fp_reset(fp_transport_t* fp) {
    if (!fp_set_wire_update(fp, FM_WI_CONTROL, (1u << 2u), 0xffffffffu)) {
        return 0;
    }
    fp_sleep_ms(fp->reset_pulse_ms);
    if (!fp_set_wire_update(fp, FM_WI_CONTROL, 0u, 0xffffffffu)) {
        return 0;
    }
    fp_sleep_ms(50u);
    return 1;
}

static int fp_send_cmd(
    fp_transport_t* fp,
    int wire_in_pageid,
    int wire_in_cmd,
    uint32_t page_id,
    uint32_t opcode,
    uint32_t len_blocks
) {
    if (!fp_set_wire_update(fp, wire_in_pageid, page_id, 0xffffffffu)) {
        return 0;
    }
    if (!fp_set_wire_update(fp, wire_in_cmd, fp_make_cmd_word(0u, opcode, len_blocks), 0xffffffffu)) {
        return 0;
    }
    if (!fp_set_wire_update(fp, wire_in_cmd, fp_make_cmd_word(1u, opcode, len_blocks), 0xffffffffu)) {
        return 0;
    }
    if (!fp_set_wire_update(fp, wire_in_cmd, fp_make_cmd_word(0u, opcode, len_blocks), 0xffffffffu)) {
        return 0;
    }
    return 1;
}

static int fp_put_page(fp_transport_t* fp, uint32_t page_id, const uint8_t* page_data, size_t len) {
    long rc;

    if (!fp->ready || page_data == NULL || len != FM_PAGE_BYTES) {
        return 0;
    }

    pthread_mutex_lock(&g_rt.io_mu);
    if (!fp_send_cmd(fp, FM_WI_PAGEID, FM_WI_CMD, page_id, FM_OP_PUT, FM_BLOCKS_PER_PAGE)) {
        pthread_mutex_unlock(&g_rt.io_mu);
        return 0;
    }

    rc = fp->WriteToBlockPipeIn(fp->dev, FM_PI_WRITE, FM_BLOCK_BYTES, (long)FM_PAGE_BYTES, page_data);
    pthread_mutex_unlock(&g_rt.io_mu);
    if (rc < 0 || rc != FM_PAGE_BYTES) {
        fp_set_error_with_detail(fp, "okFrontPanel_WriteToBlockPipeIn failed", (int)rc);
        return 0;
    }
    return 1;
}

static int fp_get_page(fp_transport_t* fp, uint32_t page_id, uint8_t* page_data, size_t len) {
    long rc;
    if (!fp->ready || page_data == NULL || len != FM_PAGE_BYTES) {
        return 0;
    }

    pthread_mutex_lock(&g_rt.io_mu);
    if (!fp_send_cmd(fp, FM_WI_GET_PAGEID, FM_WI_GET_CMD, page_id, FM_OP_GET, FM_BLOCKS_PER_PAGE)) {
        pthread_mutex_unlock(&g_rt.io_mu);
        return 0;
    }

    struct timespec t0;
    clock_gettime(CLOCK_MONOTONIC, &t0);

    while (1) {
        rc = fp->ReadFromBlockPipeOut(fp->dev, FM_PO_READ, FM_BLOCK_BYTES, (long)FM_PAGE_BYTES, page_data);
        if (rc >= 0) {
            if (rc != FM_PAGE_BYTES) {
                pthread_mutex_unlock(&g_rt.io_mu);
                fp_set_error(fp, "short read from ReadFromBlockPipeOut");
                return 0;
            }
            break;
        }

        if (rc == OK_TIMEOUT) {
            struct timespec t1;
            clock_gettime(CLOCK_MONOTONIC, &t1);
            uint64_t elapsed_ms = (uint64_t)(t1.tv_sec - t0.tv_sec) * 1000ull;
            if (t1.tv_nsec >= t0.tv_nsec) {
                elapsed_ms += (uint64_t)(t1.tv_nsec - t0.tv_nsec) / 1000000ull;
            } else {
                elapsed_ms -= 1ull;
                elapsed_ms += (uint64_t)(1000000000ll + t1.tv_nsec - t0.tv_nsec) / 1000000ull;
            }
            if (elapsed_ms < fp->read_timeout_ms) {
                pthread_mutex_unlock(&g_rt.io_mu);
                fp_sleep_ms(1u);
                pthread_mutex_lock(&g_rt.io_mu);
                continue;
            }
        }

        pthread_mutex_unlock(&g_rt.io_mu);
        fp_set_error_with_detail(fp, "okFrontPanel_ReadFromBlockPipeOut failed", (int)rc);
        return 0;
    }
    pthread_mutex_unlock(&g_rt.io_mu);

    return 1;
}

static int fp_put_page_retry(fp_transport_t* fp, uint32_t page_id, const uint8_t* page_data, size_t len, int tries) {
    int attempt;
    for (attempt = 0; attempt < tries; ++attempt) {
        if (fp_put_page(fp, page_id, page_data, len)) {
            return 1;
        }
        fp_sleep_ms(1u);
    }
    return 0;
}

static int fp_get_page_retry(fp_transport_t* fp, uint32_t page_id, uint8_t* page_data, size_t len, int tries) {
    int attempt;
    for (attempt = 0; attempt < tries; ++attempt) {
        if (fp_get_page(fp, page_id, page_data, len)) {
            return 1;
        }
        fp_sleep_ms(1u);
    }
    return 0;
}

static int create_uffd(void) {
    int flags = O_CLOEXEC | O_NONBLOCK;
    int uffd = (int)syscall(SYS_userfaultfd, flags);
#ifdef UFFD_USER_MODE_ONLY
    if (uffd == -1 && (errno == EPERM || errno == EACCES)) {
        return (int)syscall(SYS_userfaultfd, flags | UFFD_USER_MODE_ONLY);
    }
#endif
    return uffd;
}

static int resolve_copy(int uffd, uint64_t dst, const uint8_t* src, size_t len) {
    struct uffdio_copy cp;
    memset(&cp, 0, sizeof(cp));
    cp.src = (uint64_t)(uintptr_t)src;
    cp.dst = dst;
    cp.len = len;
    if (ioctl(uffd, UFFDIO_COPY, &cp) != -1) {
        return 1;
    }
    return errno == EEXIST;
}

static int resolve_copy_dontwake(int uffd, uint64_t dst, const uint8_t* src, size_t len) {
    struct uffdio_copy cp;
    memset(&cp, 0, sizeof(cp));
    cp.src = (uint64_t)(uintptr_t)src;
    cp.dst = dst;
    cp.len = len;
#ifdef UFFDIO_COPY_MODE_DONTWAKE
    cp.mode |= UFFDIO_COPY_MODE_DONTWAKE;
#endif
#ifdef UFFDIO_COPY_MODE_WP
    cp.mode |= UFFDIO_COPY_MODE_WP;
#endif
    if (ioctl(uffd, UFFDIO_COPY, &cp) != -1) {
        return 1;
    }
    return errno == EEXIST;
}

static int resolve_zero(int uffd, uint64_t dst, size_t len) {
    struct uffdio_zeropage zp;
    memset(&zp, 0, sizeof(zp));
    zp.range.start = dst;
    zp.range.len = len;
    if (ioctl(uffd, UFFDIO_ZEROPAGE, &zp) != -1) {
        return 1;
    }
    return errno == EEXIST;
}

static int resolve_zero_dontwake(int uffd, uint64_t dst, size_t len) {
    struct uffdio_zeropage zp;
    memset(&zp, 0, sizeof(zp));
    zp.range.start = dst;
    zp.range.len = len;
#ifdef UFFDIO_ZEROPAGE_MODE_DONTWAKE
    zp.mode = UFFDIO_ZEROPAGE_MODE_DONTWAKE;
#endif
    if (ioctl(uffd, UFFDIO_ZEROPAGE, &zp) != -1) {
        return 1;
    }
    return errno == EEXIST;
}

static int wake_range(int uffd, uint64_t dst, size_t len) {
    struct uffdio_range range;
    memset(&range, 0, sizeof(range));
    range.start = dst;
    range.len = len;
    if (ioctl(uffd, UFFDIO_WAKE, &range) != -1) {
        return 1;
    }
    return errno == EEXIST;
}

static int set_page_writeprotect(int uffd, uint64_t dst, size_t len, int enable) {
#ifdef UFFDIO_WRITEPROTECT
    struct uffdio_writeprotect wp;
    memset(&wp, 0, sizeof(wp));
    wp.range.start = dst;
    wp.range.len = len;
#ifdef UFFDIO_WRITEPROTECT_MODE_WP
    if (enable) {
        wp.mode = UFFDIO_WRITEPROTECT_MODE_WP;
    }
#else
    (void)enable;
#endif
    if (ioctl(uffd, UFFDIO_WRITEPROTECT, &wp) != -1) {
        return 1;
    }
    return errno == EEXIST;
#else
    (void)uffd;
    (void)dst;
    (void)len;
    (void)enable;
    return 0;
#endif
}

static int resolve_page_into_arena(uint64_t dst, const uint8_t* src, int zero_fill, int* initial_dirty) {
    int ok = 0;
    int dirty = 1;

    if (g_rt.writeprotect_enabled) {
        ok = zero_fill ? resolve_zero_dontwake(g_rt.uffd, dst, g_rt.page_size)
                       : resolve_copy_dontwake(g_rt.uffd, dst, src, g_rt.page_size);
        if (!ok) {
            return 0;
        }
        if (zero_fill) {
            if (!set_page_writeprotect(g_rt.uffd, dst, g_rt.page_size, 1)) {
                return 0;
            }
        } else {
#ifndef UFFDIO_COPY_MODE_WP
            if (!set_page_writeprotect(g_rt.uffd, dst, g_rt.page_size, 1)) {
                return 0;
            }
#endif
        }
        if (!wake_range(g_rt.uffd, dst, g_rt.page_size)) {
            return 0;
        }
        dirty = 0;
    } else {
        ok = zero_fill ? resolve_zero(g_rt.uffd, dst, g_rt.page_size)
                       : resolve_copy(g_rt.uffd, dst, src, g_rt.page_size);
        if (!ok) {
            return 0;
        }
    }

    if (initial_dirty != NULL) {
        *initial_dirty = dirty;
    }
    return 1;
}

static int fifo_push_locked(uint32_t page_id) {
    if (g_rt.fifo_tail >= g_rt.fifo_cap) {
        if (g_rt.fifo_head > 0) {
            size_t n = g_rt.fifo_tail - g_rt.fifo_head;
            memmove(g_rt.fifo_ids, g_rt.fifo_ids + g_rt.fifo_head, n * sizeof(uint32_t));
            g_rt.fifo_head = 0;
            g_rt.fifo_tail = n;
        }
        if (g_rt.fifo_tail >= g_rt.fifo_cap) {
            return 0;
        }
    }
    g_rt.fifo_ids[g_rt.fifo_tail++] = page_id;
    return 1;
}

static void fifo_rebuild_locked(void) {
    size_t i;
    g_rt.fifo_head = 0;
    g_rt.fifo_tail = 0;
    for (i = 0; i < g_rt.arena_pages && g_rt.fifo_tail < g_rt.fifo_cap; ++i) {
        if (g_rt.page_state[i] == PAGE_RESIDENT) {
            g_rt.fifo_ids[g_rt.fifo_tail++] = (uint32_t)i;
        }
    }
}

static int evict_victim_locked(uint32_t victim) {
    uint8_t* victim_addr;
    int victim_dirty;
    int victim_backed;

    if (victim >= g_rt.arena_pages) {
        return 0;
    }
    if (g_rt.page_state[victim] != PAGE_RESIDENT) {
        return 0;
    }

    victim_addr = g_rt.arena + ((size_t)victim * g_rt.page_size);
    victim_dirty = (g_rt.page_dirty != NULL) ? (g_rt.page_dirty[victim] != 0) : 1;
    victim_backed = (g_rt.page_backed != NULL) ? (g_rt.page_backed[victim] != 0) : 0;

    if (g_rt.use_fpga_io && (victim_dirty || !victim_backed)) {
        if (!fp_put_page_retry(&g_rt.fp, victim, victim_addr, g_rt.page_size, 3)) {
            farmem_log("[farmem_direct] fp_put_page failed during eviction\n");
            return 0;
        }
        g_rt.puts++;
        g_rt.bytes_put += g_rt.page_size;
        victim_backed = 1;
    }

    if (madvise(victim_addr, g_rt.page_size, MADV_DONTNEED) != 0) {
        return 0;
    }

    if (g_rt.page_dirty != NULL) {
        g_rt.page_dirty[victim] = 0;
    }
    if (g_rt.page_backed != NULL) {
        g_rt.page_backed[victim] = (uint8_t)victim_backed;
    }
    g_rt.page_state[victim] = (g_rt.use_fpga_io && victim_backed) ? PAGE_IN_FPGA : PAGE_ABSENT;
    if (g_rt.resident_count > 0) {
        g_rt.resident_count--;
    }
    g_rt.evictions++;
    return 1;
}

static int evict_one_locked_to_target(size_t target_count) {
    if (g_rt.resident_count <= target_count) {
        return 1;
    }

    while (g_rt.fifo_head < g_rt.fifo_tail) {
        uint32_t victim = g_rt.fifo_ids[g_rt.fifo_head++];
        if (evict_victim_locked(victim)) {
            return 1;
        }
    }

    /*
     * FIFO can become stale under long runs. Rebuild once from current state
     * and retry eviction to avoid spurious hard failures.
     */
    fifo_rebuild_locked();
    while (g_rt.fifo_head < g_rt.fifo_tail) {
        uint32_t victim = g_rt.fifo_ids[g_rt.fifo_head++];
        if (evict_victim_locked(victim)) {
            return 1;
        }
    }

    return (g_rt.resident_count <= target_count) ? 1 : 0;
}

static void maybe_signal_evictor_locked(void) {
    if (g_rt.evictor_started && g_rt.resident_count >= g_rt.resident_high_watermark) {
        pthread_cond_signal(&g_rt.evict_cv);
    }
}

static void* evictor_loop(void* arg) {
    (void)arg;

    pthread_mutex_lock(&g_rt.state_mu);
    while (!g_rt.stop) {
        while (!g_rt.stop &&
               (g_rt.resident_reserve_pages == 0 || g_rt.resident_count < g_rt.resident_high_watermark)) {
            pthread_cond_wait(&g_rt.evict_cv, &g_rt.state_mu);
        }
        while (!g_rt.stop && g_rt.resident_count >= g_rt.resident_high_watermark) {
            size_t target_count = (g_rt.resident_high_watermark > 0) ? (g_rt.resident_high_watermark - 1) : 0;
            if (!evict_one_locked_to_target(target_count)) {
                mark_handler_failed("evictor_loop:evict_one_locked_to_target");
                g_rt.stop = 1;
                break;
            }
        }
    }
    pthread_mutex_unlock(&g_rt.state_mu);
    return NULL;
}

static void prefetch_forward_from_fpga(uint32_t origin_page_id) {
    if (!g_rt.use_fpga_io || g_rt.prefetch_pages == 0 || g_rt.stop) {
        return;
    }

    for (size_t step = 1; step <= g_rt.prefetch_pages; ++step) {
        uint32_t page_id = origin_page_id + (uint32_t)step;
        uint64_t page_addr;
        uint8_t page[FM_PAGE_BYTES];
        int initial_dirty = 1;

        if (page_id >= g_rt.arena_pages) {
            break;
        }

        pthread_mutex_lock(&g_rt.state_mu);
        if (g_rt.stop || g_rt.handler_failed || g_rt.resident_count >= g_rt.resident_high_watermark) {
            pthread_mutex_unlock(&g_rt.state_mu);
            break;
        }
        if (g_rt.page_state[page_id] != PAGE_IN_FPGA) {
            pthread_mutex_unlock(&g_rt.state_mu);
            continue;
        }
        g_rt.page_state[page_id] = PAGE_LOADING;
        pthread_mutex_unlock(&g_rt.state_mu);

        page_addr = (uint64_t)(uintptr_t)(g_rt.arena + ((size_t)page_id * g_rt.page_size));
        if (!fp_get_page_retry(&g_rt.fp, page_id, page, sizeof(page), 3) ||
            !resolve_page_into_arena(page_addr, page, 0, &initial_dirty)) {
            pthread_mutex_lock(&g_rt.state_mu);
            g_rt.page_state[page_id] = PAGE_IN_FPGA;
            pthread_mutex_unlock(&g_rt.state_mu);
            break;
        }

        pthread_mutex_lock(&g_rt.state_mu);
        g_rt.page_state[page_id] = PAGE_RESIDENT;
        if (g_rt.page_backed != NULL) {
            g_rt.page_backed[page_id] = 1;
        }
        if (g_rt.page_dirty != NULL) {
            g_rt.page_dirty[page_id] = (uint8_t)initial_dirty;
        }
        if (!fifo_push_locked(page_id)) {
            g_rt.page_state[page_id] = PAGE_IN_FPGA;
            if (g_rt.page_dirty != NULL) {
                g_rt.page_dirty[page_id] = 0;
            }
            pthread_mutex_unlock(&g_rt.state_mu);
            break;
        }
        g_rt.resident_count++;
        g_rt.bytes_get += g_rt.page_size;
        g_rt.prefetched_pages++;
        maybe_signal_evictor_locked();
        pthread_mutex_unlock(&g_rt.state_mu);
    }
}

static void* fault_handler_loop(void* arg) {
    (void)arg;
    const uint64_t arena_base = (uint64_t)(uintptr_t)g_rt.arena;
    const uint64_t arena_end = arena_base + g_rt.arena_len;

    while (!g_rt.stop) {
        struct pollfd pfd;
        memset(&pfd, 0, sizeof(pfd));
        pfd.fd = g_rt.uffd;
        pfd.events = POLLIN;

        int prc = poll(&pfd, 1, 100);
        if (prc == 0) {
            continue;
        }
        if (prc < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (errno == EBADF && g_rt.stop) {
                break;
            }
            mark_handler_failed("fault_handler_loop:poll");
            break;
        }
        if ((pfd.revents & POLLIN) == 0) {
            continue;
        }

        struct uffd_msg msg;
        ssize_t nread = read(g_rt.uffd, &msg, sizeof(msg));
        if (nread <= 0) {
            if (nread < 0 && (errno == EAGAIN || errno == EINTR)) {
                continue;
            }
            if (errno == EBADF && g_rt.stop) {
                break;
            }
            mark_handler_failed("fault_handler_loop:read");
            break;
        }
        if ((size_t)nread != sizeof(msg)) {
            mark_handler_failed("fault_handler_loop:short_read");
            break;
        }
        if (msg.event != UFFD_EVENT_PAGEFAULT) {
            continue;
        }

        g_rt.faults_total++;
        uint64_t fault_addr = msg.arg.pagefault.address & ~(uint64_t)(g_rt.page_size - 1);
        if (fault_addr < arena_base || fault_addr >= arena_end) {
            mark_handler_failed("fault_handler_loop:fault_outside_arena");
            break;
        }

        uint32_t page_id = (uint32_t)((fault_addr - arena_base) / g_rt.page_size);
        int old_state;
        int from_fpga;
        int initial_dirty = 1;
        int new_backed = 0;
#ifdef UFFD_PAGEFAULT_FLAG_WP
        int is_wp_fault = ((msg.arg.pagefault.flags & UFFD_PAGEFAULT_FLAG_WP) != 0);
#else
        int is_wp_fault = 0;
#endif

        pthread_mutex_lock(&g_rt.state_mu);

        old_state = g_rt.page_state[page_id];
        if (is_wp_fault) {
            if (old_state != PAGE_RESIDENT) {
                pthread_mutex_unlock(&g_rt.state_mu);
                (void)wake_range(g_rt.uffd, fault_addr, g_rt.page_size);
                continue;
            }
            if (g_rt.page_dirty != NULL) {
                g_rt.page_dirty[page_id] = 1;
            }
            g_rt.faults_wp++;
            pthread_mutex_unlock(&g_rt.state_mu);

            if (!set_page_writeprotect(g_rt.uffd, fault_addr, g_rt.page_size, 0)) {
                mark_handler_failed("fault_handler_loop:wp_clear");
                break;
            }
            continue;
        }

        if (old_state == PAGE_RESIDENT || old_state == PAGE_LOADING) {
            pthread_mutex_unlock(&g_rt.state_mu);
            (void)wake_range(g_rt.uffd, fault_addr, g_rt.page_size);
            continue;
        }

        if (g_rt.resident_count >= g_rt.resident_cap_pages) {
            size_t target_count = (g_rt.resident_cap_pages > 0) ? (g_rt.resident_cap_pages - 1) : 0;
            if (!evict_one_locked_to_target(target_count)) {
                pthread_mutex_unlock(&g_rt.state_mu);
                mark_handler_failed("fault_handler_loop:evict_before_load");
                break;
            }
        }

        from_fpga = (old_state == PAGE_IN_FPGA && g_rt.use_fpga_io);
        g_rt.page_state[page_id] = PAGE_LOADING;
        pthread_mutex_unlock(&g_rt.state_mu);

        int ok = 0;
        if (from_fpga) {
            uint8_t page[FM_PAGE_BYTES];
            if (fp_get_page_retry(&g_rt.fp, page_id, page, sizeof(page), 3)) {
                ok = resolve_page_into_arena(fault_addr, page, 0, &initial_dirty);
                if (ok) {
                    g_rt.faults_get++;
                    g_rt.bytes_get += g_rt.page_size;
                    new_backed = 1;
                }
            }
        } else {
            ok = resolve_page_into_arena(fault_addr, NULL, 1, &initial_dirty);
            if (ok) {
                g_rt.faults_zero++;
                new_backed = 0;
            }
        }

        if (!ok && from_fpga) {
            ok = resolve_page_into_arena(fault_addr, NULL, 1, &initial_dirty);
            if (ok) {
                g_rt.faults_zero++;
                new_backed = 0;
            }
        }

        pthread_mutex_lock(&g_rt.state_mu);
        if (!ok) {
            g_rt.page_state[page_id] = (uint8_t)old_state;
            pthread_mutex_unlock(&g_rt.state_mu);
            mark_handler_failed("fault_handler_loop:resolve_page");
            break;
        }

        g_rt.page_state[page_id] = PAGE_RESIDENT;
        if (g_rt.page_backed != NULL) {
            g_rt.page_backed[page_id] = (uint8_t)new_backed;
        }
        if (g_rt.page_dirty != NULL) {
            g_rt.page_dirty[page_id] = (uint8_t)initial_dirty;
        }
        if (!fifo_push_locked(page_id)) {
            fifo_rebuild_locked();
        }
        if (!fifo_push_locked(page_id)) {
            pthread_mutex_unlock(&g_rt.state_mu);
            mark_handler_failed("fault_handler_loop:fifo_push");
            break;
        }
        g_rt.resident_count++;
        maybe_signal_evictor_locked();
        pthread_mutex_unlock(&g_rt.state_mu);

        if (from_fpga && ok) {
            prefetch_forward_from_fpga(page_id);
        }
    }

    return NULL;
}

static void farmem_cleanup(void) {
    if (!g_rt.initialized) {
        return;
    }

    pthread_mutex_lock(&g_rt.state_mu);
    g_rt.stop = 1;
    pthread_cond_broadcast(&g_rt.evict_cv);
    pthread_mutex_unlock(&g_rt.state_mu);

    if (g_rt.uffd >= 0) {
        close(g_rt.uffd);
        g_rt.uffd = -1;
    }
    if (g_rt.handler_started) {
        pthread_join(g_rt.handler_thread, NULL);
        g_rt.handler_started = 0;
    }
    if (g_rt.evictor_started) {
        pthread_join(g_rt.evictor_thread, NULL);
        g_rt.evictor_started = 0;
    }

    {
        char stats_buf[640];
        int n = snprintf(
            stats_buf,
            sizeof(stats_buf),
            "[farmem_direct_stats] faults_total=%llu faults_get=%llu faults_zero=%llu faults_wp=%llu evictions=%llu puts=%llu bytes_get=%llu bytes_put=%llu prefetched_pages=%llu resident_cap_pages=%zu reserve_pages=%zu high_watermark=%zu prefetch_pages=%zu arena_pages=%zu handler_failed=%d use_fpga_io=%d writeprotect_enabled=%d\n",
            (unsigned long long)g_rt.faults_total,
            (unsigned long long)g_rt.faults_get,
            (unsigned long long)g_rt.faults_zero,
            (unsigned long long)g_rt.faults_wp,
            (unsigned long long)g_rt.evictions,
            (unsigned long long)g_rt.puts,
            (unsigned long long)g_rt.bytes_get,
            (unsigned long long)g_rt.bytes_put,
            (unsigned long long)g_rt.prefetched_pages,
            g_rt.resident_cap_pages,
            g_rt.resident_reserve_pages,
            g_rt.resident_high_watermark,
            g_rt.prefetch_pages,
            g_rt.arena_pages,
            g_rt.handler_failed,
            g_rt.use_fpga_io,
            g_rt.writeprotect_enabled
        );
        if (n > 0) {
            (void)!write(STDERR_FILENO, stats_buf, (size_t)n);
        }
    }

    fp_close_device(&g_rt.fp);

    if (g_rt.arena != NULL) {
        munmap(g_rt.arena, g_rt.arena_len);
        g_rt.arena = NULL;
    }

    free(g_rt.page_state);
    g_rt.page_state = NULL;
    free(g_rt.page_dirty);
    g_rt.page_dirty = NULL;
    free(g_rt.page_backed);
    g_rt.page_backed = NULL;
    free(g_rt.fifo_ids);
    g_rt.fifo_ids = NULL;

    g_rt.enabled = 0;
    g_rt.initialized = 0;
}

static void farmem_runtime_init(void) {
    g_rt.initialized = 1;
    g_rt.enabled = read_env_bool("FM_REDIS_DIRECT_ENABLE", 1);
    if (!g_rt.enabled) {
        return;
    }

    long ps = sysconf(_SC_PAGESIZE);
    if (ps <= 0) {
        g_rt.enabled = 0;
        return;
    }
    g_rt.page_size = (size_t)ps;
    if (g_rt.page_size != FM_PAGE_BYTES) {
        g_rt.enabled = 0;
        return;
    }

    g_rt.threshold_bytes = read_env_size("FM_REDIS_DIRECT_MMAP_THRESHOLD", 1024, 256, 1ull << 30);

    size_t arena_mb = read_env_size("FM_REDIS_DIRECT_ARENA_MB", 512, 64, 64 * 1024);
    size_t resident_cap_mb = read_env_size("FM_REDIS_DIRECT_RESIDENT_CAP_MB", 16, 1, arena_mb);

    g_rt.arena_len = align_up(arena_mb * 1024ull * 1024ull, g_rt.page_size);
    g_rt.arena_pages = g_rt.arena_len / g_rt.page_size;
    g_rt.resident_cap_pages = (resident_cap_mb * 1024ull * 1024ull) / g_rt.page_size;
    if (g_rt.resident_cap_pages == 0) {
        g_rt.resident_cap_pages = 1;
    }
    if (g_rt.resident_cap_pages > g_rt.arena_pages) {
        g_rt.resident_cap_pages = g_rt.arena_pages;
    }
    {
        size_t default_reserve_pages = g_rt.resident_cap_pages / 4;
        if (default_reserve_pages > 256) {
            default_reserve_pages = 256;
        }
        g_rt.resident_reserve_pages = read_env_size(
            "FM_REDIS_DIRECT_RESERVE_PAGES",
            default_reserve_pages,
            0,
            g_rt.resident_cap_pages
        );
    }
    if (g_rt.resident_cap_pages > 1 && g_rt.resident_reserve_pages == 0) {
        g_rt.resident_reserve_pages = 1;
    }
    if (g_rt.resident_reserve_pages >= g_rt.resident_cap_pages) {
        g_rt.resident_reserve_pages = g_rt.resident_cap_pages - 1;
    }
    g_rt.resident_high_watermark = g_rt.resident_cap_pages - g_rt.resident_reserve_pages;
    g_rt.prefetch_pages = read_env_size("FM_REDIS_DIRECT_PREFETCH_PAGES", 4, 0, 32);

    g_rt.arena = mmap(NULL, g_rt.arena_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (g_rt.arena == MAP_FAILED) {
        g_rt.arena = NULL;
        g_rt.enabled = 0;
        return;
    }

    g_rt.page_state = (uint8_t*)calloc(g_rt.arena_pages, 1);
    g_rt.page_dirty = (uint8_t*)calloc(g_rt.arena_pages, 1);
    g_rt.page_backed = (uint8_t*)calloc(g_rt.arena_pages, 1);
    g_rt.fifo_cap = g_rt.arena_pages * 2 + 1024;
    g_rt.fifo_ids = (uint32_t*)malloc(g_rt.fifo_cap * sizeof(uint32_t));
    if (g_rt.page_state == NULL || g_rt.page_dirty == NULL || g_rt.page_backed == NULL || g_rt.fifo_ids == NULL) {
        farmem_cleanup();
        g_rt.enabled = 0;
        return;
    }

    g_rt.alloc_next = 0;
    g_rt.free_head_off = k_invalid_off;
    g_rt.fifo_head = 0;
    g_rt.fifo_tail = 0;
    g_rt.resident_count = 0;
    g_rt.stop = 0;
    g_rt.handler_failed = 0;

    g_rt.use_fpga_io = read_env_bool("FM_REDIS_DIRECT_USE_FPGA", 1);
    g_rt.writeprotect_enabled = 0;
    g_rt.fp.read_timeout_ms = (uint32_t)read_env_size("FM_FP_READ_TIMEOUT_MS", 5000, 100, 60000);
    g_rt.fp.reset_pulse_ms = (uint32_t)read_env_size("FM_FP_RESET_PULSE_MS", 50, 1, 1000);

    if (g_rt.use_fpga_io) {
        if (!fp_open_device(&g_rt.fp)) {
            farmem_log("[farmem_direct] FrontPanel open failed; disabling farmem allocator\n");
            farmem_cleanup();
            g_rt.enabled = 0;
            return;
        }
        if (!fp_reset(&g_rt.fp)) {
            farmem_log("[farmem_direct] FrontPanel reset failed; disabling farmem allocator\n");
            farmem_cleanup();
            g_rt.enabled = 0;
            return;
        }
    }

    g_rt.uffd = create_uffd();
    if (g_rt.uffd < 0) {
        farmem_log("[farmem_direct] userfaultfd unavailable; falling back to libc allocator path\n");
        farmem_cleanup();
        g_rt.enabled = 0;
        return;
    }

    struct uffdio_api api;
    memset(&api, 0, sizeof(api));
    api.api = UFFD_API;
    if (ioctl(g_rt.uffd, UFFDIO_API, &api) == -1) {
        farmem_cleanup();
        g_rt.enabled = 0;
        return;
    }

    struct uffdio_register reg;
    memset(&reg, 0, sizeof(reg));
    reg.range.start = (uint64_t)(uintptr_t)g_rt.arena;
    reg.range.len = g_rt.arena_len;
    reg.mode = UFFDIO_REGISTER_MODE_MISSING;
#ifdef UFFDIO_REGISTER_MODE_WP
    if (g_rt.use_fpga_io) {
        reg.mode |= UFFDIO_REGISTER_MODE_WP;
        if (ioctl(g_rt.uffd, UFFDIO_REGISTER, &reg) == -1) {
            reg.mode = UFFDIO_REGISTER_MODE_MISSING;
            if (ioctl(g_rt.uffd, UFFDIO_REGISTER, &reg) == -1) {
                farmem_cleanup();
                g_rt.enabled = 0;
                return;
            }
        } else {
            g_rt.writeprotect_enabled = 1;
        }
    } else
#endif
    {
        if (ioctl(g_rt.uffd, UFFDIO_REGISTER, &reg) == -1) {
            farmem_cleanup();
            g_rt.enabled = 0;
            return;
        }
    }

    if (pthread_create(&g_rt.handler_thread, NULL, fault_handler_loop, NULL) != 0) {
        farmem_cleanup();
        g_rt.enabled = 0;
        return;
    }
    g_rt.handler_started = 1;
    if (pthread_create(&g_rt.evictor_thread, NULL, evictor_loop, NULL) != 0) {
        farmem_cleanup();
        g_rt.enabled = 0;
        return;
    }
    g_rt.evictor_started = 1;

    atexit(farmem_cleanup);

    if (g_rt.use_fpga_io) {
        farmem_log("[farmem_direct] FPGA-backed pager allocator enabled\n");
    } else {
        farmem_log("[farmem_direct] pager allocator enabled (zero-fill only)\n");
    }
}

static inline void farmem_ensure_init(void) {
    pthread_once(&g_rt.once, farmem_runtime_init);
}

static farmem_hdr_t* header_from_ptr(void* ptr) {
    if (ptr == NULL) {
        return NULL;
    }
    return ((farmem_hdr_t*)ptr) - 1;
}

static void* libc_alloc_with_header(size_t size, int zero) {
    if (size == 0) {
        size = 1;
    }

    size_t total = sizeof(farmem_hdr_t) + size;
    farmem_hdr_t* h = (farmem_hdr_t*)malloc(total);
    if (h == NULL) {
        return NULL;
    }

    h->magic = k_farmem_magic;
    h->type = FARMEM_TYPE_LIBC;
    h->reserved = 0;
    h->requested = size;
    h->block_size = total;
    h->next_free_off = k_invalid_off;

    void* out = (void*)(h + 1);
    if (zero) {
        memset(out, 0, size);
    }
    return out;
}

static void* arena_alloc_with_header(size_t size, int zero) {
    if (size == 0) {
        size = 1;
    }

    size_t need = align_up(sizeof(farmem_hdr_t) + size, 16);

    pthread_mutex_lock(&g_rt.alloc_mu);

    size_t prev = k_invalid_off;
    size_t cur = g_rt.free_head_off;
    while (cur != k_invalid_off) {
        farmem_hdr_t* fh = (farmem_hdr_t*)(g_rt.arena + cur);
        if (fh->type == FARMEM_TYPE_FREED && fh->block_size >= need) {
            if (prev == k_invalid_off) {
                g_rt.free_head_off = fh->next_free_off;
            } else {
                farmem_hdr_t* ph = (farmem_hdr_t*)(g_rt.arena + prev);
                ph->next_free_off = fh->next_free_off;
            }

            fh->magic = k_farmem_magic;
            fh->type = FARMEM_TYPE_ARENA;
            fh->reserved = 0;
            fh->requested = size;
            fh->next_free_off = k_invalid_off;
            pthread_mutex_unlock(&g_rt.alloc_mu);

            void* out = (void*)(fh + 1);
            if (zero) {
                memset(out, 0, size);
            }
            return out;
        }

        prev = cur;
        cur = fh->next_free_off;
    }

    if (g_rt.alloc_next + need > g_rt.arena_len) {
        pthread_mutex_unlock(&g_rt.alloc_mu);
        return NULL;
    }

    farmem_hdr_t* h = (farmem_hdr_t*)(g_rt.arena + g_rt.alloc_next);
    g_rt.alloc_next += need;
    pthread_mutex_unlock(&g_rt.alloc_mu);

    h->magic = k_farmem_magic;
    h->type = FARMEM_TYPE_ARENA;
    h->reserved = 0;
    h->requested = size;
    h->block_size = need;
    h->next_free_off = k_invalid_off;

    void* out = (void*)(h + 1);
    if (zero) {
        memset(out, 0, size);
    }
    return out;
}

void* farmem_malloc(size_t size) {
    farmem_ensure_init();

    if (!g_rt.enabled || size < g_rt.threshold_bytes || g_rt.handler_failed) {
        return libc_alloc_with_header(size, 0);
    }

    void* out = arena_alloc_with_header(size, 0);
    if (out != NULL) {
        return out;
    }
    return libc_alloc_with_header(size, 0);
}

void* farmem_calloc(size_t nmemb, size_t size) {
    farmem_ensure_init();

    if (nmemb == 0 || size == 0) {
        return farmem_malloc(1);
    }
    if (size > ((size_t)-1) / nmemb) {
        return NULL;
    }
    size_t total = nmemb * size;

    if (!g_rt.enabled || total < g_rt.threshold_bytes || g_rt.handler_failed) {
        return libc_alloc_with_header(total, 1);
    }

    void* out = arena_alloc_with_header(total, 1);
    if (out != NULL) {
        return out;
    }
    return libc_alloc_with_header(total, 1);
}

size_t farmem_usable_size(void* ptr) {
    if (ptr == NULL) {
        return 0;
    }

    farmem_hdr_t* h = header_from_ptr(ptr);
    if (h != NULL && h->magic == k_farmem_magic) {
        return h->requested;
    }

#if defined(__GLIBC__) || defined(__FreeBSD__) || defined(__APPLE__)
    return malloc_usable_size(ptr);
#else
    return 0;
#endif
}

void farmem_free(void* ptr) {
    if (ptr == NULL) {
        return;
    }

    farmem_hdr_t* h = header_from_ptr(ptr);
    if (h == NULL || h->magic != k_farmem_magic) {
        free(ptr);
        return;
    }

    if (h->type == FARMEM_TYPE_LIBC) {
        h->type = FARMEM_TYPE_FREED;
        free(h);
        return;
    }

    if (h->type == FARMEM_TYPE_ARENA) {
        size_t off = (size_t)((uint8_t*)h - g_rt.arena);
        pthread_mutex_lock(&g_rt.alloc_mu);
        h->type = FARMEM_TYPE_FREED;
        h->requested = 0;
        h->next_free_off = g_rt.free_head_off;
        g_rt.free_head_off = off;
        pthread_mutex_unlock(&g_rt.alloc_mu);
        return;
    }
}

void* farmem_realloc(void* ptr, size_t size) {
    if (ptr == NULL) {
        return farmem_malloc(size);
    }

    if (size == 0) {
        farmem_free(ptr);
        return NULL;
    }

    farmem_hdr_t* h = header_from_ptr(ptr);
    if (h == NULL || h->magic != k_farmem_magic) {
        return realloc(ptr, size);
    }

    if (h->requested >= size) {
        h->requested = size;
        return ptr;
    }

    void* np = farmem_malloc(size);
    if (np == NULL) {
        return NULL;
    }

    size_t copy_sz = h->requested;
    if (copy_sz > size) {
        copy_sz = size;
    }
    memcpy(np, ptr, copy_sz);
    farmem_free(ptr);
    return np;
}

int farmem_reset_stats(void) {
    farmem_ensure_init();

    pthread_mutex_lock(&g_rt.state_mu);
    g_rt.faults_total = 0;
    g_rt.faults_get = 0;
    g_rt.faults_zero = 0;
    g_rt.faults_wp = 0;
    g_rt.evictions = 0;
    g_rt.puts = 0;
    g_rt.bytes_get = 0;
    g_rt.bytes_put = 0;
    g_rt.prefetched_pages = 0;
    pthread_mutex_unlock(&g_rt.state_mu);
    return 0;
}

int farmem_get_stats(farmem_stats_t* out_stats) {
    if (out_stats == NULL) {
        return -1;
    }

    farmem_ensure_init();
    memset(out_stats, 0, sizeof(*out_stats));

    pthread_mutex_lock(&g_rt.state_mu);
    out_stats->faults_total = g_rt.faults_total;
    out_stats->faults_get = g_rt.faults_get;
    out_stats->faults_zero = g_rt.faults_zero;
    out_stats->faults_wp = g_rt.faults_wp;
    out_stats->evictions = g_rt.evictions;
    out_stats->puts = g_rt.puts;
    out_stats->bytes_get = g_rt.bytes_get;
    out_stats->bytes_put = g_rt.bytes_put;
    out_stats->prefetched_pages = g_rt.prefetched_pages;
    out_stats->resident_cap_pages = g_rt.resident_cap_pages;
    out_stats->reserve_pages = g_rt.resident_reserve_pages;
    out_stats->high_watermark = g_rt.resident_high_watermark;
    out_stats->prefetch_pages = g_rt.prefetch_pages;
    out_stats->arena_pages = g_rt.arena_pages;
    out_stats->handler_failed = g_rt.handler_failed;
    out_stats->use_fpga_io = g_rt.use_fpga_io;
    out_stats->writeprotect_enabled = g_rt.writeprotect_enabled;
    pthread_mutex_unlock(&g_rt.state_mu);
    return 0;
}
