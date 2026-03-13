#include "fm_transport.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

struct options_t {
    uint32_t base_page_id = 0x10;
    size_t pages = 1;
    size_t random_ops = 0;
    uint32_t seed = 0x1a2b3c4d;
    bool pages_set = false;
};

static void print_usage(const char* prog) {
    std::fprintf(
        stderr,
        "Usage:\n"
        "  %s [page_id]\n"
        "  %s [--page-id <id>] [--pages <count>] [--random <ops>] [--seed <seed>]\n"
        "\n"
        "Examples:\n"
        "  %s\n"
        "  %s --pages 256\n"
        "  %s --pages 256 --random 10000 --seed 12345\n",
        prog,
        prog,
        prog,
        prog,
        prog
    );
}

static bool parse_u32(const char* s, uint32_t* out) {
    if (s == nullptr || out == nullptr) {
        return false;
    }
    char* end = nullptr;
    unsigned long v = std::strtoul(s, &end, 0);
    if (end == s || *end != '\0') {
        return false;
    }
    *out = static_cast<uint32_t>(v);
    return true;
}

static bool parse_size(const char* s, size_t* out) {
    if (s == nullptr || out == nullptr) {
        return false;
    }
    char* end = nullptr;
    unsigned long long v = std::strtoull(s, &end, 0);
    if (end == s || *end != '\0') {
        return false;
    }
    *out = static_cast<size_t>(v);
    return true;
}

static bool parse_options(int argc, char** argv, options_t* opts) {
    if (opts == nullptr) {
        return false;
    }

    bool positional_page_id_used = false;
    for (int i = 1; i < argc; ++i) {
        const char* a = argv[i];

        if (std::strcmp(a, "--help") == 0 || std::strcmp(a, "-h") == 0) {
            print_usage(argv[0]);
            std::exit(0);
        } else if (std::strcmp(a, "--page-id") == 0) {
            if (i + 1 >= argc || !parse_u32(argv[++i], &opts->base_page_id)) {
                return false;
            }
        } else if (std::strcmp(a, "--pages") == 0) {
            if (i + 1 >= argc || !parse_size(argv[++i], &opts->pages)) {
                return false;
            }
            opts->pages_set = true;
        } else if (std::strcmp(a, "--random") == 0) {
            if (i + 1 >= argc || !parse_size(argv[++i], &opts->random_ops)) {
                return false;
            }
        } else if (std::strcmp(a, "--seed") == 0) {
            if (i + 1 >= argc || !parse_u32(argv[++i], &opts->seed)) {
                return false;
            }
        } else if (a[0] != '-' && !positional_page_id_used) {
            if (!parse_u32(a, &opts->base_page_id)) {
                return false;
            }
            positional_page_id_used = true;
        } else {
            return false;
        }
    }

    if (opts->pages == 0) {
        return false;
    }
    return true;
}

static void fill_page_pattern(uint32_t page_id, uint32_t version, std::vector<uint8_t>& out) {
    for (size_t i = 0; i < out.size(); ++i) {
        const uint32_t v = static_cast<uint32_t>(page_id * 131u + version * 17u + i * 7u + 3u);
        out[i] = static_cast<uint8_t>(v & 0xffu);
    }
}

static bool verify_page(uint32_t page_id, const std::vector<uint8_t>& expected, const std::vector<uint8_t>& actual) {
    auto mismatch = std::mismatch(expected.begin(), expected.end(), actual.begin());
    if (mismatch.first != expected.end()) {
        const size_t idx = static_cast<size_t>(mismatch.first - expected.begin());
        std::fprintf(
            stderr,
            "mismatch page=0x%08x byte=%zu wrote=%02x read=%02x\n",
            page_id,
            idx,
            static_cast<unsigned>(*mismatch.first),
            static_cast<unsigned>(*mismatch.second)
        );
        return false;
    }
    return true;
}

static int put_and_get_one_page(fm_transport_t* transport, uint32_t page_id) {
    std::vector<uint8_t> payload(FM_TRANSPORT_PAGE_BYTES);
    std::vector<uint8_t> readback(FM_TRANSPORT_PAGE_BYTES, 0);
    fill_page_pattern(page_id, 1, payload);

    int rc = fm_transport_put_page(transport, page_id, payload.data(), payload.size());
    if (rc != FM_TRANSPORT_OK) {
        std::fprintf(stderr, "put_page failed: rc=%d msg=%s\n", rc, fm_transport_last_error(transport));
        return rc;
    }

    rc = fm_transport_get_page(transport, page_id, readback.data(), readback.size());
    if (rc != FM_TRANSPORT_OK) {
        std::fprintf(stderr, "get_page failed: rc=%d msg=%s\n", rc, fm_transport_last_error(transport));
        return rc;
    }

    if (!verify_page(page_id, payload, readback)) {
        return FM_TRANSPORT_EIO;
    }

    std::printf("PUT+GET+VERIFY PASS: page 0x%08x (%d bytes)\n", page_id, FM_TRANSPORT_PAGE_BYTES);
    return FM_TRANSPORT_OK;
}

static int sequential_pages_test(fm_transport_t* transport, uint32_t base_page_id, size_t pages) {
    std::vector<uint8_t> readback(FM_TRANSPORT_PAGE_BYTES);
    std::vector<std::vector<uint8_t>> expected(pages, std::vector<uint8_t>(FM_TRANSPORT_PAGE_BYTES));

    for (size_t i = 0; i < pages; ++i) {
        const uint32_t page_id = base_page_id + static_cast<uint32_t>(i);
        fill_page_pattern(page_id, 1, expected[i]);
        const int rc = fm_transport_put_page(transport, page_id, expected[i].data(), expected[i].size());
        if (rc != FM_TRANSPORT_OK) {
            std::fprintf(stderr, "put_page failed at page 0x%08x: rc=%d msg=%s\n", page_id, rc, fm_transport_last_error(transport));
            return rc;
        }
    }

    for (size_t i = 0; i < pages; ++i) {
        const uint32_t page_id = base_page_id + static_cast<uint32_t>(i);
        const int rc = fm_transport_get_page(transport, page_id, readback.data(), readback.size());
        if (rc != FM_TRANSPORT_OK) {
            std::fprintf(stderr, "get_page failed at page 0x%08x: rc=%d msg=%s\n", page_id, rc, fm_transport_last_error(transport));
            return rc;
        }
        if (!verify_page(page_id, expected[i], readback)) {
            return FM_TRANSPORT_EIO;
        }
    }

    std::printf("SEQUENTIAL PASS: pages=%zu start=0x%08x (%d bytes/page)\n", pages, base_page_id, FM_TRANSPORT_PAGE_BYTES);
    return FM_TRANSPORT_OK;
}

static int random_mix_test(
    fm_transport_t* transport,
    uint32_t base_page_id,
    size_t page_space,
    size_t random_ops,
    uint32_t seed
) {
    std::mt19937 rng(seed);
    std::uniform_int_distribution<size_t> page_dist(0, page_space - 1);
    std::uniform_int_distribution<int> op_dist(0, 1);

    std::unordered_map<uint32_t, std::vector<uint8_t>> expected;
    std::unordered_map<uint32_t, uint32_t> versions;
    std::vector<uint8_t> readback(FM_TRANSPORT_PAGE_BYTES);
    size_t puts = 0;
    size_t gets = 0;

    for (size_t op = 0; op < random_ops; ++op) {
        const uint32_t page_id = base_page_id + static_cast<uint32_t>(page_dist(rng));
        const bool has_page = expected.find(page_id) != expected.end();
        const bool do_put = !has_page || (op_dist(rng) == 0);

        if (do_put) {
            const uint32_t version = ++versions[page_id];
            std::vector<uint8_t> payload(FM_TRANSPORT_PAGE_BYTES);
            fill_page_pattern(page_id, version, payload);

            const int rc = fm_transport_put_page(transport, page_id, payload.data(), payload.size());
            if (rc != FM_TRANSPORT_OK) {
                std::fprintf(stderr, "random PUT failed at op=%zu page=0x%08x rc=%d msg=%s\n", op, page_id, rc, fm_transport_last_error(transport));
                return rc;
            }
            expected[page_id] = std::move(payload);
            ++puts;
        } else {
            const int rc = fm_transport_get_page(transport, page_id, readback.data(), readback.size());
            if (rc != FM_TRANSPORT_OK) {
                std::fprintf(stderr, "random GET failed at op=%zu page=0x%08x rc=%d msg=%s\n", op, page_id, rc, fm_transport_last_error(transport));
                return rc;
            }
            if (!verify_page(page_id, expected.at(page_id), readback)) {
                std::fprintf(stderr, "random GET verification failed at op=%zu page=0x%08x\n", op, page_id);
                return FM_TRANSPORT_EIO;
            }
            ++gets;
        }
    }

    // Final sweep verifies all pages touched during the random phase.
    for (const auto& kv : expected) {
        const uint32_t page_id = kv.first;
        const int rc = fm_transport_get_page(transport, page_id, readback.data(), readback.size());
        if (rc != FM_TRANSPORT_OK) {
            std::fprintf(stderr, "final GET failed at page=0x%08x rc=%d msg=%s\n", page_id, rc, fm_transport_last_error(transport));
            return rc;
        }
        if (!verify_page(page_id, kv.second, readback)) {
            std::fprintf(stderr, "final verification failed at page=0x%08x\n", page_id);
            return FM_TRANSPORT_EIO;
        }
    }

    std::printf(
        "RANDOM PASS: ops=%zu puts=%zu gets=%zu pages_touched=%zu page_space=%zu seed=%u\n",
        random_ops,
        puts,
        gets,
        expected.size(),
        page_space,
        seed
    );
    return FM_TRANSPORT_OK;
}

int main(int argc, char** argv) {
    options_t opts;
    if (!parse_options(argc, argv, &opts)) {
        print_usage(argv[0]);
        return 2;
    }

    fm_transport_config_t cfg;
    fm_transport_default_config(&cfg);

    fm_transport_t* transport = nullptr;
    int rc = fm_transport_open(&transport, &cfg);
    if (rc != FM_TRANSPORT_OK) {
        std::fprintf(stderr, "open failed: rc=%d msg=%s\n", rc, fm_transport_last_open_error());
        return 1;
    }

    rc = fm_transport_reset(transport);
    if (rc != FM_TRANSPORT_OK) {
        std::fprintf(stderr, "reset failed: rc=%d msg=%s\n", rc, fm_transport_last_error(transport));
        fm_transport_close(transport);
        return 1;
    }

    if (!opts.pages_set && opts.random_ops == 0) {
        rc = put_and_get_one_page(transport, opts.base_page_id);
        fm_transport_close(transport);
        return (rc == FM_TRANSPORT_OK) ? 0 : 1;
    }

    const size_t page_space = opts.pages_set ? opts.pages : 256;
    if (opts.pages_set) {
        rc = sequential_pages_test(transport, opts.base_page_id, opts.pages);
        if (rc != FM_TRANSPORT_OK) {
            fm_transport_close(transport);
            return 1;
        }
    }

    if (opts.random_ops > 0) {
        rc = random_mix_test(transport, opts.base_page_id, page_space, opts.random_ops, opts.seed);
        if (rc != FM_TRANSPORT_OK) {
            fm_transport_close(transport);
            return 1;
        }
    }

    std::printf("ALL REQUESTED TESTS PASSED\n");
    fm_transport_close(transport);
    return 0;
}
