#include <errno.h>
#include <fcntl.h>
#include <linux/userfaultfd.h>
#include <poll.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

struct options_t {
    size_t arena_mb = 1024;
    size_t touch_pages = 4096;
    bool use_zeropage = true;
    uint8_t pattern_seed = 0x5a;
};

struct pager_ctx_t {
    int uffd = -1;
    uint8_t* arena = nullptr;
    size_t arena_len = 0;
    size_t page_size = 4096;
    bool use_zeropage = true;
    uint8_t pattern_seed = 0x5a;
    std::atomic<bool> stop{false};
    std::atomic<uint64_t> faults{0};
    std::atomic<uint64_t> resolved_zeropage{0};
    std::atomic<uint64_t> resolved_copy{0};
};

static void print_usage(const char* prog) {
    std::cerr
        << "Usage: " << prog << " [--arena-mb N] [--touch-pages N] [--mode zeropage|copy] [--seed N]\n"
        << "Example: " << prog << " --arena-mb 1024 --touch-pages 4096 --mode zeropage\n";
}

static bool parse_u64(const char* s, uint64_t* out) {
    if (s == nullptr || out == nullptr) {
        return false;
    }
    char* end = nullptr;
    unsigned long long v = strtoull(s, &end, 0);
    if (end == s || *end != '\0') {
        return false;
    }
    *out = static_cast<uint64_t>(v);
    return true;
}

static bool parse_options(int argc, char** argv, options_t* opts) {
    if (opts == nullptr) {
        return false;
    }

    for (int i = 1; i < argc; ++i) {
        const char* a = argv[i];
        if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            print_usage(argv[0]);
            exit(0);
        }
        if (strcmp(a, "--arena-mb") == 0) {
            uint64_t v = 0;
            if (i + 1 >= argc || !parse_u64(argv[++i], &v) || v == 0) {
                return false;
            }
            opts->arena_mb = static_cast<size_t>(v);
            continue;
        }
        if (strcmp(a, "--touch-pages") == 0) {
            uint64_t v = 0;
            if (i + 1 >= argc || !parse_u64(argv[++i], &v) || v == 0) {
                return false;
            }
            opts->touch_pages = static_cast<size_t>(v);
            continue;
        }
        if (strcmp(a, "--mode") == 0) {
            if (i + 1 >= argc) {
                return false;
            }
            const char* mode = argv[++i];
            if (strcmp(mode, "zeropage") == 0) {
                opts->use_zeropage = true;
            } else if (strcmp(mode, "copy") == 0) {
                opts->use_zeropage = false;
            } else {
                return false;
            }
            continue;
        }
        if (strcmp(a, "--seed") == 0) {
            uint64_t v = 0;
            if (i + 1 >= argc || !parse_u64(argv[++i], &v)) {
                return false;
            }
            opts->pattern_seed = static_cast<uint8_t>(v & 0xffu);
            continue;
        }
        return false;
    }

    return true;
}

static uint8_t pattern_byte(uint64_t page_index, size_t byte_index, uint8_t seed) {
    return static_cast<uint8_t>((seed + (page_index * 31u) + (byte_index * 7u)) & 0xffu);
}

static void fill_page_pattern(uint8_t* dst, size_t len, uint64_t page_index, uint8_t seed) {
    for (size_t i = 0; i < len; ++i) {
        dst[i] = pattern_byte(page_index, i, seed);
    }
}

static int create_uffd() {
    return static_cast<int>(syscall(SYS_userfaultfd, O_CLOEXEC | O_NONBLOCK));
}

static void fault_handler_loop(pager_ctx_t* ctx) {
    std::vector<uint8_t> pagebuf(ctx->page_size, 0);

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
        if (nread == 0) {
            break;
        }
        if (nread < 0) {
            if (errno == EAGAIN || errno == EINTR) {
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

        const uint64_t fault_addr = msg.arg.pagefault.address & ~(static_cast<uint64_t>(ctx->page_size - 1));
        if (ctx->use_zeropage) {
            uffdio_zeropage zp{};
            zp.range.start = fault_addr;
            zp.range.len = ctx->page_size;
            zp.mode = 0;
            zp.zeropage = 0;
            if (ioctl(ctx->uffd, UFFDIO_ZEROPAGE, &zp) == -1) {
                std::cerr << "UFFDIO_ZEROPAGE failed: " << strerror(errno) << "\n";
                break;
            }
            ctx->resolved_zeropage.fetch_add(1, std::memory_order_relaxed);
            continue;
        }

        const uint64_t page_index = (fault_addr - reinterpret_cast<uint64_t>(ctx->arena)) / ctx->page_size;
        fill_page_pattern(pagebuf.data(), pagebuf.size(), page_index, ctx->pattern_seed);

        uffdio_copy cp{};
        cp.src = reinterpret_cast<uint64_t>(pagebuf.data());
        cp.dst = fault_addr;
        cp.len = ctx->page_size;
        cp.mode = 0;
        cp.copy = 0;
        if (ioctl(ctx->uffd, UFFDIO_COPY, &cp) == -1) {
            std::cerr << "UFFDIO_COPY failed: " << strerror(errno) << "\n";
            break;
        }
        ctx->resolved_copy.fetch_add(1, std::memory_order_relaxed);
    }
}

int main(int argc, char** argv) {
    options_t opts;
    if (!parse_options(argc, argv, &opts)) {
        print_usage(argv[0]);
        return 2;
    }

    const long page_size_l = sysconf(_SC_PAGESIZE);
    if (page_size_l <= 0) {
        std::cerr << "failed to get system page size\n";
        return 1;
    }
    const size_t page_size = static_cast<size_t>(page_size_l);

    size_t arena_len = opts.arena_mb * 1024ull * 1024ull;
    arena_len = (arena_len / page_size) * page_size;
    if (arena_len < page_size) {
        std::cerr << "arena is too small\n";
        return 1;
    }

    void* arena = mmap(nullptr, arena_len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (arena == MAP_FAILED) {
        std::cerr << "mmap failed: " << strerror(errno) << "\n";
        return 1;
    }

    int uffd = create_uffd();
    if (uffd == -1) {
        std::cerr << "userfaultfd failed: " << strerror(errno) << "\n";
        if (errno == EPERM) {
            std::cerr << "Hint: enable userfaultfd for unprivileged users:\n"
                      << "  sudo sysctl vm.unprivileged_userfaultfd=1\n";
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
    ctx.arena = static_cast<uint8_t*>(arena);
    ctx.arena_len = arena_len;
    ctx.page_size = page_size;
    ctx.use_zeropage = opts.use_zeropage;
    ctx.pattern_seed = opts.pattern_seed;

    std::thread handler(fault_handler_loop, &ctx);

    const size_t arena_pages = arena_len / page_size;
    const size_t touch_pages = std::min(opts.touch_pages, arena_pages);
    std::cout << "arena=" << opts.arena_mb << "MB pagesize=" << page_size << " touch_pages=" << touch_pages
              << " mode=" << (opts.use_zeropage ? "zeropage" : "copy") << "\n";

    bool ok = true;
    for (size_t i = 0; i < touch_pages; ++i) {
        const size_t off = i * page_size;
        const uint8_t first = ctx.arena[off];
        if (opts.use_zeropage) {
            if (first != 0) {
                std::cerr << "unexpected non-zero page data at page " << i << ": " << static_cast<unsigned>(first) << "\n";
                ok = false;
                break;
            }
        } else {
            const uint8_t want = pattern_byte(static_cast<uint64_t>(i), 0, opts.pattern_seed);
            if (first != want) {
                std::cerr << "pattern mismatch at page " << i << ": got=" << static_cast<unsigned>(first)
                          << " want=" << static_cast<unsigned>(want) << "\n";
                ok = false;
                break;
            }
        }

        ctx.arena[off] = static_cast<uint8_t>(i & 0xffu);
    }

    uint64_t checksum = 0;
    for (size_t i = 0; i < touch_pages && ok; ++i) {
        const size_t off = i * page_size;
        const uint8_t got = ctx.arena[off];
        const uint8_t want = static_cast<uint8_t>(i & 0xffu);
        if (got != want) {
            std::cerr << "write/read mismatch at page " << i << ": got=" << static_cast<unsigned>(got)
                      << " want=" << static_cast<unsigned>(want) << "\n";
            ok = false;
            break;
        }
        checksum += got;
    }

    ctx.stop.store(true, std::memory_order_relaxed);
    close(uffd);
    handler.join();
    munmap(arena, arena_len);

    std::cout << "faults=" << ctx.faults.load() << " zeropage=" << ctx.resolved_zeropage.load()
              << " copy=" << ctx.resolved_copy.load() << " checksum=" << checksum << "\n";

    if (!ok) {
        std::cerr << "FAIL: userfaultfd handling test failed\n";
        return 1;
    }

    std::cout << "PASS: missing-page faults handled and resolved correctly\n";
    return 0;
}
