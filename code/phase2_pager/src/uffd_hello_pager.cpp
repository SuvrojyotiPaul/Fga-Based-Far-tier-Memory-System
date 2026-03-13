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
#include <iostream>
#include <thread>

namespace {
constexpr size_t kArenaMB = 1024;    // 1 GB virtual arena.
constexpr size_t kTouchPages = 4096; // Number of pages the test will touch.
} // namespace

struct pager_ctx_t {
    int uffd = -1;
    size_t page_size = 4096;
    std::atomic<bool> stop{false};
    std::atomic<uint64_t> faults{0};
};

static int create_uffd() {
    return static_cast<int>(syscall(SYS_userfaultfd, O_CLOEXEC | O_NONBLOCK));
}

static void fault_handler_loop(pager_ctx_t* ctx) {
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
            break;
        }
        if (static_cast<size_t>(nread) != sizeof(msg)) {
            std::cerr << "short read from userfaultfd\n";
            break;
        }
        if (msg.event != UFFD_EVENT_PAGEFAULT) {
            continue;
        }

        ctx->faults.fetch_add(1, std::memory_order_relaxed);
        const uint64_t fault_addr =
            msg.arg.pagefault.address & ~(static_cast<uint64_t>(ctx->page_size - 1));

        uffdio_zeropage zp{};
        zp.range.start = fault_addr;
        zp.range.len = ctx->page_size;
        zp.mode = 0;
        zp.zeropage = 0;
        if (ioctl(ctx->uffd, UFFDIO_ZEROPAGE, &zp) == -1) {
            std::cerr << "UFFDIO_ZEROPAGE failed: " << strerror(errno) << "\n";
            break;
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

    size_t arena_len = kArenaMB * 1024ull * 1024ull;
    arena_len = (arena_len / page_size) * page_size;
    void* arena = mmap(nullptr, arena_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (arena == MAP_FAILED) {
        std::cerr << "mmap failed: " << strerror(errno) << "\n";
        return 1;
    }

    int uffd = create_uffd();
    if (uffd == -1) {
        std::cerr << "userfaultfd failed: " << strerror(errno) << "\n";
        if (errno == EPERM) {
            std::cerr << "Hint: sudo sysctl vm.unprivileged_userfaultfd=1\n";
        }
        munmap(arena, arena_len);
        return 1;
    }

    uffdio_api api{};
    api.api = UFFD_API;
    api.features = 0;
    if (ioctl(uffd, UFFDIO_API, &api) == -1) {
        std::cerr << "UFFDIO_API failed: " << strerror(errno) << "\n";
        close(uffd);
        munmap(arena, arena_len);
        return 1;
    }

    uffdio_register reg{};
    reg.range.start = reinterpret_cast<uint64_t>(arena);
    reg.range.len = arena_len;
    reg.mode = UFFDIO_REGISTER_MODE_MISSING;
    if (ioctl(uffd, UFFDIO_REGISTER, &reg) == -1) {
        std::cerr << "UFFDIO_REGISTER failed: " << strerror(errno) << "\n";
        close(uffd);
        munmap(arena, arena_len);
        return 1;
    }

    pager_ctx_t ctx{};
    ctx.uffd = uffd;
    ctx.page_size = page_size;

    std::thread handler(fault_handler_loop, &ctx);

    auto* bytes = static_cast<uint8_t*>(arena);
    const size_t arena_pages = arena_len / page_size;
    const size_t touch_pages = std::min(kTouchPages, arena_pages);

    bool ok = true;
    for (size_t i = 0; i < touch_pages; ++i) {
        const size_t off = i * page_size;
        if (bytes[off] != 0) {
            std::cerr << "expected zero-filled page, got non-zero at page " << i << "\n";
            ok = false;
            break;
        }
        bytes[off] = static_cast<uint8_t>(i & 0xffu);
    }

    for (size_t i = 0; i < touch_pages && ok; ++i) {
        const size_t off = i * page_size;
        const uint8_t want = static_cast<uint8_t>(i & 0xffu);
        if (bytes[off] != want) {
            std::cerr << "write/read mismatch at page " << i << "\n";
            ok = false;
            break;
        }
    }

    ctx.stop.store(true, std::memory_order_relaxed);
    close(uffd);
    handler.join();
    munmap(arena, arena_len);

    if (!ok) {
        std::cerr << "FAIL: userfaultfd hello pager test failed\n";
        return 1;
    }

    std::cout << "faults_handled=" << ctx.faults.load() << "\n";
    std::cout << "PASS: missing-page faults handled with UFFDIO_ZEROPAGE\n";
    return 0;
}
