#include "fm_transport.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/userfaultfd.h>
#include <poll.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <array>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <iostream>
#include <mutex>
#include <thread>
#include <vector>

namespace {
constexpr size_t kArenaMB = 64;
constexpr size_t kTouchPages = 128;
constexpr size_t kPreloadPages = 16;
constexpr size_t kResidentCapPages = 32;
constexpr size_t kPrefetchPages = 4;
constexpr size_t kPageBytes = FM_TRANSPORT_PAGE_BYTES;
} // namespace

enum class page_state_t : uint8_t {
    ABSENT = 0,
    IN_FPGA = 1,
    RESIDENT = 2,
    LOADING = 3
};

struct pager_ctx_t {
    int uffd = -1;
    uint8_t* arena = nullptr;
    size_t arena_len = 0;
    size_t page_size = 4096;
    bool writeprotect_enabled = false;
    size_t prefetch_pages = 0;
    fm_transport_t* transport = nullptr;
    std::vector<page_state_t>* page_state = nullptr;
    std::vector<uint8_t>* page_dirty = nullptr;
    std::vector<uint8_t>* page_backed = nullptr;
    std::deque<uint32_t>* resident_fifo = nullptr;
    std::mutex state_mu;
    std::condition_variable evict_cv;
    size_t resident_count = 0;
    size_t resident_cap_pages = 0;
    size_t resident_reserve_pages = 0;
    size_t resident_high_watermark = 0;
    bool evictor_started = false;
    std::atomic<bool> stop{false};
    std::atomic<bool> handler_failed{false};
    std::atomic<uint64_t> faults_total{0};
    std::atomic<uint64_t> faults_get{0};
    std::atomic<uint64_t> faults_zero{0};
    std::atomic<uint64_t> faults_wp{0};
    std::atomic<uint64_t> evictions{0};
    std::atomic<uint64_t> puts{0};
    std::atomic<uint64_t> prefetched_pages{0};
};

static uint8_t preload_pattern_byte(uint32_t page_id, size_t byte_index) {
    return static_cast<uint8_t>((0x5au + static_cast<uint32_t>(byte_index * 17u) + (page_id * 29u)) & 0xffu);
}

static uint8_t write_pattern_byte(uint32_t page_id, size_t byte_index) {
    return static_cast<uint8_t>((0x33u + static_cast<uint32_t>(byte_index * 7u) + (page_id * 13u)) & 0xffu);
}

static void fill_preload_pattern(uint32_t page_id, uint8_t* dst, size_t len) {
    for (size_t i = 0; i < len; ++i) {
        dst[i] = preload_pattern_byte(page_id, i);
    }
}

static int create_uffd() {
    const int flags = O_CLOEXEC | O_NONBLOCK;
    int uffd = static_cast<int>(syscall(SYS_userfaultfd, flags));
#ifdef UFFD_USER_MODE_ONLY
    if (uffd == -1 && (errno == EPERM || errno == EACCES)) {
        return static_cast<int>(syscall(SYS_userfaultfd, flags | UFFD_USER_MODE_ONLY));
    }
#endif
    return uffd;
}

static bool resolve_with_zero(int uffd, uint64_t fault_addr, size_t page_size) {
    uffdio_zeropage zp{};
    zp.range.start = fault_addr;
    zp.range.len = page_size;
    zp.mode = 0;
    zp.zeropage = 0;
    if (ioctl(uffd, UFFDIO_ZEROPAGE, &zp) != -1) {
        return true;
    }
    return errno == EEXIST;
}

static bool resolve_with_zero_dontwake(int uffd, uint64_t fault_addr, size_t page_size) {
    uffdio_zeropage zp{};
    zp.range.start = fault_addr;
    zp.range.len = page_size;
#ifdef UFFDIO_ZEROPAGE_MODE_DONTWAKE
    zp.mode = UFFDIO_ZEROPAGE_MODE_DONTWAKE;
#endif
    zp.zeropage = 0;
    if (ioctl(uffd, UFFDIO_ZEROPAGE, &zp) != -1) {
        return true;
    }
    return errno == EEXIST;
}

static bool wake_range(int uffd, uint64_t fault_addr, size_t page_size) {
    uffdio_range range{};
    range.start = fault_addr;
    range.len = page_size;
    if (ioctl(uffd, UFFDIO_WAKE, &range) != -1) {
        return true;
    }
    return errno == EEXIST;
}

static bool set_writeprotect(int uffd, uint64_t fault_addr, size_t page_size, bool enable) {
#ifdef UFFDIO_WRITEPROTECT
    uffdio_writeprotect wp{};
    wp.range.start = fault_addr;
    wp.range.len = page_size;
#ifdef UFFDIO_WRITEPROTECT_MODE_WP
    if (enable) {
        wp.mode = UFFDIO_WRITEPROTECT_MODE_WP;
    }
#else
    (void)enable;
#endif
    if (ioctl(uffd, UFFDIO_WRITEPROTECT, &wp) != -1) {
        return true;
    }
    return errno == EEXIST;
#else
    (void)uffd;
    (void)fault_addr;
    (void)page_size;
    (void)enable;
    return false;
#endif
}

static bool resolve_with_copy(
    int uffd,
    uint64_t fault_addr,
    size_t page_size,
    fm_transport_t* transport,
    uint32_t page_id
) {
    std::array<uint8_t, kPageBytes> page{};
    int trc = fm_transport_get_page(transport, page_id, page.data(), page.size());
    if (trc != FM_TRANSPORT_OK) {
        std::cerr << "fm_transport_get_page failed for page_id=" << page_id << ": "
                  << fm_transport_last_error(transport) << "\n";
        return false;
    }

    uffdio_copy cp{};
    cp.src = reinterpret_cast<uint64_t>(page.data());
    cp.dst = fault_addr;
    cp.len = page_size;
    cp.mode = 0;
    cp.copy = 0;
    if (ioctl(uffd, UFFDIO_COPY, &cp) != -1) {
        return true;
    }
    return errno == EEXIST;
}

static bool resolve_with_copy_dontwake(
    int uffd,
    uint64_t fault_addr,
    size_t page_size,
    fm_transport_t* transport,
    uint32_t page_id
) {
    std::array<uint8_t, kPageBytes> page{};
    int trc = fm_transport_get_page(transport, page_id, page.data(), page.size());
    if (trc != FM_TRANSPORT_OK) {
        std::cerr << "fm_transport_get_page failed for page_id=" << page_id << ": "
                  << fm_transport_last_error(transport) << "\n";
        return false;
    }

    uffdio_copy cp{};
    cp.src = reinterpret_cast<uint64_t>(page.data());
    cp.dst = fault_addr;
    cp.len = page_size;
#ifdef UFFDIO_COPY_MODE_DONTWAKE
    cp.mode |= UFFDIO_COPY_MODE_DONTWAKE;
#endif
#ifdef UFFDIO_COPY_MODE_WP
    cp.mode |= UFFDIO_COPY_MODE_WP;
#endif
    cp.copy = 0;
    if (ioctl(uffd, UFFDIO_COPY, &cp) != -1) {
        return true;
    }
    return errno == EEXIST;
}

static bool resolve_page(
    pager_ctx_t* ctx,
    uint64_t fault_addr,
    bool from_fpga,
    uint32_t page_id,
    bool* initial_dirty
) {
    bool ok = false;
    bool dirty = true;

    if (ctx->writeprotect_enabled) {
        ok = from_fpga ? resolve_with_copy_dontwake(ctx->uffd, fault_addr, ctx->page_size, ctx->transport, page_id)
                       : resolve_with_zero_dontwake(ctx->uffd, fault_addr, ctx->page_size);
        if (!ok) {
            return false;
        }
        if (!from_fpga) {
            if (!set_writeprotect(ctx->uffd, fault_addr, ctx->page_size, true)) {
                return false;
            }
        } else {
#ifndef UFFDIO_COPY_MODE_WP
            if (!set_writeprotect(ctx->uffd, fault_addr, ctx->page_size, true)) {
                return false;
            }
#endif
        }
        if (!wake_range(ctx->uffd, fault_addr, ctx->page_size)) {
            return false;
        }
        dirty = false;
    } else {
        ok = from_fpga ? resolve_with_copy(ctx->uffd, fault_addr, ctx->page_size, ctx->transport, page_id)
                       : resolve_with_zero(ctx->uffd, fault_addr, ctx->page_size);
        if (!ok) {
            return false;
        }
    }

    if (initial_dirty != nullptr) {
        *initial_dirty = dirty;
    }
    return true;
}

static bool evict_one_locked_to_target(pager_ctx_t* ctx, size_t target_count) {
    if (ctx->resident_count <= target_count) {
        return true;
    }

    while (true) {
        if (ctx->resident_fifo->empty()) {
            std::cerr << "resident FIFO empty while eviction is required\n";
            return false;
        }

        const uint32_t victim = ctx->resident_fifo->front();
        ctx->resident_fifo->pop_front();
        if ((*ctx->page_state)[victim] != page_state_t::RESIDENT) {
            continue;
        }

        uint8_t* victim_addr = ctx->arena + (static_cast<size_t>(victim) * ctx->page_size);
        const bool victim_dirty = ((*ctx->page_dirty)[victim] != 0);
        bool victim_backed = ((*ctx->page_backed)[victim] != 0);
        if (victim_dirty || !victim_backed) {
            int trc = fm_transport_put_page(ctx->transport, victim, victim_addr, ctx->page_size);
            if (trc != FM_TRANSPORT_OK) {
                std::cerr << "fm_transport_put_page failed for victim " << victim << ": "
                          << fm_transport_last_error(ctx->transport) << "\n";
                return false;
            }
            ctx->puts.fetch_add(1, std::memory_order_relaxed);
            victim_backed = true;
        }

        if (madvise(victim_addr, ctx->page_size, MADV_DONTNEED) != 0) {
            std::cerr << "madvise(MADV_DONTNEED) failed for victim " << victim << ": " << strerror(errno) << "\n";
            return false;
        }

        (*ctx->page_dirty)[victim] = 0;
        (*ctx->page_backed)[victim] = victim_backed ? 1u : 0u;
        (*ctx->page_state)[victim] = victim_backed ? page_state_t::IN_FPGA : page_state_t::ABSENT;
        --ctx->resident_count;
        ctx->evictions.fetch_add(1, std::memory_order_relaxed);
        return true;
    }

    std::cerr << "resident FIFO empty while eviction is required\n";
    return false;
}

static void maybe_signal_evictor_locked(pager_ctx_t* ctx) {
    if (ctx->evictor_started && ctx->resident_count >= ctx->resident_high_watermark) {
        ctx->evict_cv.notify_one();
    }
}

static void evictor_loop(pager_ctx_t* ctx) {
    std::unique_lock<std::mutex> lock(ctx->state_mu);

    while (!ctx->stop.load(std::memory_order_relaxed)) {
        while (!ctx->stop.load(std::memory_order_relaxed) &&
               (ctx->resident_reserve_pages == 0 || ctx->resident_count < ctx->resident_high_watermark)) {
            ctx->evict_cv.wait(lock);
        }

        while (!ctx->stop.load(std::memory_order_relaxed) && ctx->resident_count >= ctx->resident_high_watermark) {
            const size_t target_count = (ctx->resident_high_watermark > 0) ? (ctx->resident_high_watermark - 1) : 0;
            if (!evict_one_locked_to_target(ctx, target_count)) {
                ctx->handler_failed.store(true, std::memory_order_relaxed);
                ctx->stop.store(true, std::memory_order_relaxed);
                break;
            }
        }
    }
}

static void prefetch_forward(pager_ctx_t* ctx, uint32_t origin_page_id) {
    if (ctx->prefetch_pages == 0) {
        return;
    }

    const uint64_t arena_base = reinterpret_cast<uint64_t>(ctx->arena);
    const size_t arena_pages = ctx->arena_len / ctx->page_size;

    for (size_t step = 1; step <= ctx->prefetch_pages; ++step) {
        const uint32_t page_id = origin_page_id + static_cast<uint32_t>(step);
        if (page_id >= arena_pages) {
            break;
        }
        std::unique_lock<std::mutex> lock(ctx->state_mu);
        if (ctx->stop.load(std::memory_order_relaxed) || ctx->handler_failed.load(std::memory_order_relaxed) ||
            ctx->resident_count >= ctx->resident_high_watermark) {
            break;
        }
        if ((*ctx->page_state)[page_id] != page_state_t::IN_FPGA) {
            continue;
        }

        const uint64_t prefault_addr = arena_base + (static_cast<uint64_t>(page_id) * ctx->page_size);
        (*ctx->page_state)[page_id] = page_state_t::LOADING;
        lock.unlock();

        bool initial_dirty = true;
        if (!resolve_page(ctx, prefault_addr, true, page_id, &initial_dirty)) {
            lock.lock();
            (*ctx->page_state)[page_id] = page_state_t::IN_FPGA;
            return;
        }

        lock.lock();
        (*ctx->page_state)[page_id] = page_state_t::RESIDENT;
        (*ctx->page_backed)[page_id] = 1;
        (*ctx->page_dirty)[page_id] = initial_dirty ? 1u : 0u;
        ctx->resident_fifo->push_back(page_id);
        ++ctx->resident_count;
        ctx->prefetched_pages.fetch_add(1, std::memory_order_relaxed);
        maybe_signal_evictor_locked(ctx);
    }
}

static void fault_handler_loop(pager_ctx_t* ctx) {
    const uint64_t arena_base = reinterpret_cast<uint64_t>(ctx->arena);
    const uint64_t arena_end = arena_base + ctx->arena_len;
    constexpr int kLoadingWaitTries = 200;
    constexpr auto kLoadingWaitSleep = std::chrono::milliseconds(1);

    while (!ctx->stop.load(std::memory_order_relaxed)) {
        pollfd pfd{};
        pfd.fd = ctx->uffd;
        pfd.events = POLLIN;

        int prc = poll(&pfd, 1, 100);
        if (prc == 0) {
            continue;
        }
        if (prc < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (errno == EBADF && ctx->stop.load(std::memory_order_relaxed)) {
                break;
            }
            std::cerr << "poll(userfaultfd) failed: " << strerror(errno) << "\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }
        if ((pfd.revents & POLLIN) == 0) {
            continue;
        }

        uffd_msg msg{};
        ssize_t nread = read(ctx->uffd, &msg, sizeof(msg));
        if (nread <= 0) {
            if (nread < 0 && (errno == EAGAIN || errno == EINTR)) {
                continue;
            }
            if (errno == EBADF && ctx->stop.load(std::memory_order_relaxed)) {
                break;
            }
            std::cerr << "read(userfaultfd) failed: " << strerror(errno) << "\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }
        if (static_cast<size_t>(nread) != sizeof(msg)) {
            std::cerr << "short read from userfaultfd\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }
        if (msg.event != UFFD_EVENT_PAGEFAULT) {
            continue;
        }

        ctx->faults_total.fetch_add(1, std::memory_order_relaxed);
        const uint64_t fault_addr =
            msg.arg.pagefault.address & ~(static_cast<uint64_t>(ctx->page_size - 1));

        if (fault_addr < arena_base || fault_addr >= arena_end) {
            std::cerr << "fault outside arena: 0x" << std::hex << fault_addr << std::dec << "\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }

        const uint32_t page_id = static_cast<uint32_t>((fault_addr - arena_base) / ctx->page_size);
#ifdef UFFD_PAGEFAULT_FLAG_WP
        const bool is_wp_fault = ((msg.arg.pagefault.flags & UFFD_PAGEFAULT_FLAG_WP) != 0);
#else
        const bool is_wp_fault = false;
#endif
        page_state_t old_state;
        bool from_fpga = false;
        bool already_resident = false;

        std::unique_lock<std::mutex> lock(ctx->state_mu);
        old_state = (*ctx->page_state)[page_id];
        from_fpga = (old_state == page_state_t::IN_FPGA);
        already_resident = (old_state == page_state_t::RESIDENT);

        if (is_wp_fault) {
            if (!already_resident) {
                lock.unlock();
                std::cerr << "unexpected WP fault on non-resident page_id=" << page_id << "\n";
                ctx->handler_failed.store(true, std::memory_order_relaxed);
                break;
            }
            (*ctx->page_dirty)[page_id] = 1;
            ctx->faults_wp.fetch_add(1, std::memory_order_relaxed);
            lock.unlock();
            if (!set_writeprotect(ctx->uffd, fault_addr, ctx->page_size, false)) {
                std::cerr << "failed to clear write-protect for page_id=" << page_id << ": " << strerror(errno)
                          << "\n";
                ctx->handler_failed.store(true, std::memory_order_relaxed);
                break;
            }
            continue;
        }

        if (already_resident) {
            lock.unlock();
            std::cerr << "unexpected missing fault on resident page_id=" << page_id << "\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }
        if (old_state == page_state_t::LOADING) {
            lock.unlock();
            bool cleared = false;
            for (int i = 0; i < kLoadingWaitTries; ++i) {
                std::this_thread::sleep_for(kLoadingWaitSleep);
                std::lock_guard<std::mutex> guard(ctx->state_mu);
                if ((*ctx->page_state)[page_id] != page_state_t::LOADING) {
                    cleared = true;
                    break;
                }
            }
            if (!cleared) {
                std::cerr << "page_id=" << page_id << " stayed LOADING too long\n";
                ctx->handler_failed.store(true, std::memory_order_relaxed);
            }
            continue;
        }

        if (!already_resident && ctx->resident_count >= ctx->resident_cap_pages) {
            const size_t target_count = (ctx->resident_cap_pages > 0) ? (ctx->resident_cap_pages - 1) : 0;
            if (!evict_one_locked_to_target(ctx, target_count)) {
                lock.unlock();
                ctx->handler_failed.store(true, std::memory_order_relaxed);
                break;
            }
        }

        (*ctx->page_state)[page_id] = page_state_t::LOADING;
        lock.unlock();

        bool initial_dirty = true;
        bool ok = resolve_page(ctx, fault_addr, from_fpga, page_id, &initial_dirty);
        if (from_fpga) {
            if (ok) {
                ctx->faults_get.fetch_add(1, std::memory_order_relaxed);
            }
        } else {
            if (ok) {
                ctx->faults_zero.fetch_add(1, std::memory_order_relaxed);
            }
        }

        // Keep this fallback to avoid deadlocking the faulting thread on transport failure.
        if (!ok && from_fpga) {
            ok = resolve_page(ctx, fault_addr, false, page_id, &initial_dirty);
            if (ok) {
                ctx->faults_zero.fetch_add(1, std::memory_order_relaxed);
            }
            ctx->handler_failed.store(true, std::memory_order_relaxed);
        }

        lock.lock();
        if (!ok) {
            (*ctx->page_state)[page_id] = old_state;
            lock.unlock();
            std::cerr << "fault resolution failed for page_id=" << page_id << ": " << strerror(errno) << "\n";
            ctx->handler_failed.store(true, std::memory_order_relaxed);
            break;
        }

        if (!already_resident) {
            (*ctx->page_state)[page_id] = page_state_t::RESIDENT;
            (*ctx->page_backed)[page_id] = from_fpga ? 1u : 0u;
            (*ctx->page_dirty)[page_id] = initial_dirty ? 1u : 0u;
            ctx->resident_fifo->push_back(page_id);
            ++ctx->resident_count;
            maybe_signal_evictor_locked(ctx);
        } else {
            (*ctx->page_state)[page_id] = page_state_t::RESIDENT;
        }
        lock.unlock();

        if (from_fpga) {
            prefetch_forward(ctx, page_id);
        }
    }
}

int main() {
    const long page_size_l = sysconf(_SC_PAGESIZE);
    if (page_size_l <= 0) {
        std::cerr << "failed to get page size\n";
        return 1;
    }
    const size_t page_size = static_cast<size_t>(page_size_l);
    if (page_size != kPageBytes) {
        std::cerr << "this demo expects 4KB OS pages, got " << page_size << "\n";
        return 1;
    }

    size_t arena_len = kArenaMB * 1024ull * 1024ull;
    arena_len = (arena_len / page_size) * page_size;
    void* arena = mmap(nullptr, arena_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (arena == MAP_FAILED) {
        std::cerr << "mmap failed: " << strerror(errno) << "\n";
        return 1;
    }

    fm_transport_t* transport = nullptr;
    fm_transport_config_t cfg{};
    fm_transport_default_config(&cfg);
    int trc = fm_transport_open(&transport, &cfg);
    if (trc != FM_TRANSPORT_OK) {
        std::cerr << "fm_transport_open failed: " << fm_transport_last_open_error() << "\n";
        munmap(arena, arena_len);
        return 1;
    }
    trc = fm_transport_reset(transport);
    if (trc != FM_TRANSPORT_OK) {
        std::cerr << "fm_transport_reset failed: " << fm_transport_last_error(transport) << "\n";
        fm_transport_close(transport);
        munmap(arena, arena_len);
        return 1;
    }

    const size_t arena_pages = arena_len / page_size;
    const size_t touch_pages = std::min(kTouchPages, arena_pages);
    const size_t preload_pages = std::min(kPreloadPages, touch_pages);
    const size_t resident_cap = std::min(kResidentCapPages, touch_pages);
    std::vector<page_state_t> page_state(arena_pages, page_state_t::ABSENT);
    std::vector<uint8_t> page_dirty(arena_pages, 0);
    std::vector<uint8_t> page_backed(arena_pages, 0);
    std::deque<uint32_t> resident_fifo;

    std::array<uint8_t, kPageBytes> put_buf{};
    for (size_t i = 0; i < preload_pages; ++i) {
        fill_preload_pattern(static_cast<uint32_t>(i), put_buf.data(), put_buf.size());
        trc = fm_transport_put_page(transport, static_cast<uint32_t>(i), put_buf.data(), put_buf.size());
        if (trc != FM_TRANSPORT_OK) {
            std::cerr << "fm_transport_put_page failed at page " << i << ": " << fm_transport_last_error(transport)
                      << "\n";
            fm_transport_close(transport);
            munmap(arena, arena_len);
            return 1;
        }
        page_state[i] = page_state_t::IN_FPGA;
        page_backed[i] = 1;
    }

    int uffd = create_uffd();
    if (uffd == -1) {
        std::cerr << "userfaultfd failed: " << strerror(errno) << "\n";
        if (errno == EPERM) {
            std::cerr << "Hint: sudo sysctl vm.unprivileged_userfaultfd=1\n";
        }
        fm_transport_close(transport);
        munmap(arena, arena_len);
        return 1;
    }

    bool ok = true;
    pager_ctx_t ctx{};
    std::thread handler;
    std::thread evictor;

    uffdio_api api{};
    api.api = UFFD_API;
    api.features = 0;
    if (ioctl(uffd, UFFDIO_API, &api) == -1) {
        std::cerr << "UFFDIO_API failed: " << strerror(errno) << "\n";
        ok = false;
    }

    if (ok) {
        uffdio_register reg{};
        reg.range.start = reinterpret_cast<uint64_t>(arena);
        reg.range.len = arena_len;
        reg.mode = UFFDIO_REGISTER_MODE_MISSING;
#ifdef UFFDIO_REGISTER_MODE_WP
        reg.mode |= UFFDIO_REGISTER_MODE_WP;
#endif
        if (ioctl(uffd, UFFDIO_REGISTER, &reg) == -1) {
#ifdef UFFDIO_REGISTER_MODE_WP
            reg.mode = UFFDIO_REGISTER_MODE_MISSING;
            if (ioctl(uffd, UFFDIO_REGISTER, &reg) == -1) {
                std::cerr << "UFFDIO_REGISTER failed: " << strerror(errno) << "\n";
                ok = false;
            }
            if (ok) {
                ctx.writeprotect_enabled = false;
            }
#else
            std::cerr << "UFFDIO_REGISTER failed: " << strerror(errno) << "\n";
            ok = false;
#endif
        } else {
            ctx.writeprotect_enabled = true;
        }
    }

    if (ok) {
        ctx.uffd = uffd;
        ctx.arena = static_cast<uint8_t*>(arena);
        ctx.arena_len = arena_len;
        ctx.page_size = page_size;
        ctx.prefetch_pages = kPrefetchPages;
        ctx.transport = transport;
        ctx.page_state = &page_state;
        ctx.page_dirty = &page_dirty;
        ctx.page_backed = &page_backed;
        ctx.resident_fifo = &resident_fifo;
        ctx.resident_cap_pages = std::max<size_t>(1, resident_cap);
        size_t default_reserve_pages = ctx.resident_cap_pages / 4;
        if (default_reserve_pages > 256) {
            default_reserve_pages = 256;
        }
        ctx.resident_reserve_pages = default_reserve_pages;
        if (ctx.resident_cap_pages > 1 && ctx.resident_reserve_pages == 0) {
            ctx.resident_reserve_pages = 1;
        }
        if (ctx.resident_reserve_pages >= ctx.resident_cap_pages) {
            ctx.resident_reserve_pages = ctx.resident_cap_pages - 1;
        }
        ctx.resident_high_watermark = ctx.resident_cap_pages - ctx.resident_reserve_pages;
        handler = std::thread(fault_handler_loop, &ctx);
        ctx.evictor_started = true;
        evictor = std::thread(evictor_loop, &ctx);
    }

    auto* bytes = static_cast<uint8_t*>(arena);
    std::vector<uint8_t> expected(touch_pages * page_size, 0);

    // Pass 1: first-touch every page, verify initial source (GET or zero), then write unique data.
    for (size_t i = 0; i < touch_pages && ok; ++i) {
        const size_t off = i * page_size;
        if (i < preload_pages) {
            for (size_t b = 0; b < page_size; ++b) {
                const uint8_t want = preload_pattern_byte(static_cast<uint32_t>(i), b);
                if (bytes[off + b] != want) {
                    std::cerr << "GET verification failed at page " << i << " byte " << b << "\n";
                    ok = false;
                    break;
                }
            }
        } else {
            for (size_t b = 0; b < page_size; ++b) {
                if (bytes[off + b] != 0) {
                    std::cerr << "zero-page verification failed at page " << i << " byte " << b << "\n";
                    ok = false;
                    break;
                }
            }
        }
        if (!ok) {
            break;
        }

        for (size_t b = 0; b < page_size; ++b) {
            const uint8_t v = write_pattern_byte(static_cast<uint32_t>(i), b);
            bytes[off + b] = v;
            expected[off + b] = v;
        }
    }

    // Pass 2: re-touch all pages; evicted pages must refault and GET the same bytes back.
    for (size_t i = 0; i < touch_pages && ok; ++i) {
        const size_t off = i * page_size;
        for (size_t b = 0; b < page_size; ++b) {
            if (bytes[off + b] != expected[off + b]) {
                std::cerr << "retouch mismatch at page " << i << " byte " << b << "\n";
                ok = false;
                break;
            }
        }
    }

    if (ctx.evictions.load(std::memory_order_relaxed) == 0) {
        std::cerr << "expected evictions but got 0 (touch_pages=" << touch_pages
                  << ", resident_cap=" << ctx.resident_cap_pages << ")\n";
        ok = false;
    }

    if (ctx.handler_failed.load(std::memory_order_relaxed)) {
        ok = false;
    }

    ctx.stop.store(true, std::memory_order_relaxed);
    ctx.evict_cv.notify_all();
    close(uffd);
    if (handler.joinable()) {
        handler.join();
    }
    if (evictor.joinable()) {
        evictor.join();
    }
    fm_transport_close(transport);
    munmap(arena, arena_len);

    if (!ok) {
        std::cerr << "FAIL: Phase 2.4 minimal pager test failed\n";
        return 1;
    }

    std::cout << "faults_total=" << ctx.faults_total.load() << " faults_get=" << ctx.faults_get.load()
              << " faults_zero=" << ctx.faults_zero.load() << " faults_wp=" << ctx.faults_wp.load()
              << " evictions=" << ctx.evictions.load() << " puts=" << ctx.puts.load()
              << " prefetched_pages=" << ctx.prefetched_pages.load() << " resident_cap=" << ctx.resident_cap_pages
              << " reserve_pages=" << ctx.resident_reserve_pages << " high_watermark=" << ctx.resident_high_watermark
              << " writeprotect=" << (ctx.writeprotect_enabled ? 1 : 0) << "\n";
    std::cout << "PASS: Phase 2.4 minimal resident-cap eviction + refault correctness works\n";
    return 0;
}
