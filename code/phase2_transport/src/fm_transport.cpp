#include "fm_transport.h"

#include <okFrontPanel.h>

#include <chrono>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

struct fm_transport {
    okCFrontPanel dev;
    fm_transport_config_t cfg;
    std::string last_error;
    mutable std::mutex mutex;
};

static thread_local std::string g_last_open_error;
static constexpr size_t kPageBytes = FM_TRANSPORT_PAGE_BYTES;
static constexpr size_t kBlockBytes = FM_TRANSPORT_BLOCK_BYTES;
static constexpr uint32_t kBlocksPerPage = FM_TRANSPORT_BLOCKS_PER_PAGE;

static uint32_t make_cmd_word(uint32_t go, uint32_t opcode, uint32_t len_blocks) {
    return (go & 1u) | ((opcode & 0x3u) << 1u) | ((len_blocks & 0xffffu) << 3u);
}

static int set_error_locked(fm_transport* t, int code, const std::string& message) {
    t->last_error = message;
    return code;
}

static int set_wire_and_update_locked(fm_transport* t, int ep, uint32_t value, uint32_t mask = 0xffffffffu) {
    auto ec = t->dev.SetWireInValue(ep, value, mask);
    if (ec != okCFrontPanel::NoError) {
        return set_error_locked(
            t,
            FM_TRANSPORT_EFRONTPANEL,
            "SetWireInValue failed: " + std::to_string(ec) + " | " + t->dev.GetLastErrorMessage()
        );
    }

    ec = t->dev.UpdateWireIns();
    if (ec != okCFrontPanel::NoError) {
        return set_error_locked(
            t,
            FM_TRANSPORT_EFRONTPANEL,
            "UpdateWireIns failed: " + std::to_string(ec) + " | " + t->dev.GetLastErrorMessage()
        );
    }

    return FM_TRANSPORT_OK;
}

static int send_cmd_locked(
    fm_transport* t,
    int wire_in_pageid,
    int wire_in_cmd,
    uint32_t page_id,
    uint32_t opcode,
    uint32_t len_blocks
) {
    int rc = set_wire_and_update_locked(t, wire_in_pageid, page_id);
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    rc = set_wire_and_update_locked(t, wire_in_cmd, make_cmd_word(0u, opcode, len_blocks));
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    rc = set_wire_and_update_locked(t, wire_in_cmd, make_cmd_word(1u, opcode, len_blocks));
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    return set_wire_and_update_locked(t, wire_in_cmd, make_cmd_word(0u, opcode, len_blocks));
}

void fm_transport_default_config(fm_transport_config_t* cfg) {
    if (cfg == nullptr) {
        return;
    }

    std::memset(cfg, 0, sizeof(*cfg));
    cfg->serial = "";
    cfg->page_bytes = FM_TRANSPORT_PAGE_BYTES;
    cfg->block_bytes = FM_TRANSPORT_BLOCK_BYTES;
    cfg->wire_in_control = 0x00;
    cfg->wire_in_pageid = 0x01;
    cfg->wire_in_cmd = 0x02;
    cfg->wire_in_get_pageid = 0x03;
    cfg->wire_in_get_cmd = 0x04;
    cfg->pipe_in_write = 0x80;
    cfg->pipe_out_read = 0xA0;
    cfg->op_put = 1;
    cfg->op_get = 2;
    cfg->read_timeout_ms = 5000;
    cfg->reset_pulse_ms = 50;
}

int fm_transport_open(fm_transport_t** out_transport, const fm_transport_config_t* cfg) {
    g_last_open_error.clear();

    if (out_transport == nullptr) {
        g_last_open_error = "out_transport is null";
        return FM_TRANSPORT_EINVAL;
    }
    *out_transport = nullptr;

    fm_transport_config_t effective_cfg;
    if (cfg == nullptr) {
        fm_transport_default_config(&effective_cfg);
    } else {
        effective_cfg = *cfg;
    }

    if (effective_cfg.page_bytes != kPageBytes || effective_cfg.block_bytes != kBlockBytes) {
        g_last_open_error = "transport is fixed to 4KB pages and 512B block transfers";
        return FM_TRANSPORT_EINVAL;
    }

    std::unique_ptr<fm_transport> transport(new fm_transport{});
    transport->cfg = effective_cfg;

    const char* serial = transport->cfg.serial ? transport->cfg.serial : "";
    auto ec = transport->dev.OpenBySerial(serial);
    if (ec != okCFrontPanel::NoError) {
        transport->last_error =
            "OpenBySerial failed: " + std::to_string(ec) + " | " + transport->dev.GetLastErrorMessage();
        g_last_open_error = transport->last_error;
        return FM_TRANSPORT_EOPEN;
    }

    if (!transport->dev.IsFrontPanelEnabled()) {
        transport->last_error = "FrontPanel is not enabled on the currently loaded bitfile";
        g_last_open_error = transport->last_error;
        return FM_TRANSPORT_EFRONTPANEL;
    }

    // Keep FrontPanel I/O synchronous inside the calling thread.
    // This avoids extra internal worker activity from colliding with userfaultfd handling.
    transport->dev.EnableAsynchronousTransfers(false);
    transport->dev.SetTimeout(static_cast<int>(transport->cfg.read_timeout_ms));

    *out_transport = transport.release();
    return FM_TRANSPORT_OK;
}

void fm_transport_close(fm_transport_t* transport) {
    delete transport;
}

const char* fm_transport_last_open_error(void) {
    return g_last_open_error.c_str();
}

int fm_transport_reset(fm_transport_t* transport) {
    if (transport == nullptr) {
        return FM_TRANSPORT_EINVAL;
    }

    std::lock_guard<std::mutex> lock(transport->mutex);
    const uint32_t reset_bit = (1u << 2u);

    int rc = set_wire_and_update_locked(transport, transport->cfg.wire_in_control, reset_bit);
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    std::this_thread::sleep_for(std::chrono::milliseconds(transport->cfg.reset_pulse_ms));

    rc = set_wire_and_update_locked(transport, transport->cfg.wire_in_control, 0u);
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    std::this_thread::sleep_for(std::chrono::milliseconds(50));
    return FM_TRANSPORT_OK;
}

int fm_transport_put_page(
    fm_transport_t* transport,
    uint32_t page_id,
    const void* page_data,
    size_t size_bytes
) {
    if (transport == nullptr || page_data == nullptr) {
        return FM_TRANSPORT_EINVAL;
    }
    if (size_bytes != kPageBytes) {
        return FM_TRANSPORT_EINVAL;
    }

    std::lock_guard<std::mutex> lock(transport->mutex);

    int rc = send_cmd_locked(
        transport,
        transport->cfg.wire_in_pageid,
        transport->cfg.wire_in_cmd,
        page_id,
        transport->cfg.op_put,
        kBlocksPerPage
    );
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    const auto* bytes = static_cast<const unsigned char*>(page_data);
    long fp_rc = transport->dev.WriteToBlockPipeIn(
        transport->cfg.pipe_in_write,
        static_cast<int>(kBlockBytes),
        static_cast<long>(kPageBytes),
        bytes
    );
    if (fp_rc < 0) {
        return set_error_locked(
            transport,
            FM_TRANSPORT_EFRONTPANEL,
            "WriteToBlockPipeIn failed: " + std::to_string(fp_rc) + " | " + transport->dev.GetLastErrorMessage()
        );
    }
    if (static_cast<size_t>(fp_rc) != kPageBytes) {
        return set_error_locked(
            transport,
            FM_TRANSPORT_EIO,
            "WriteToBlockPipeIn short write: expected " + std::to_string(kPageBytes) + " got " +
                std::to_string(fp_rc)
        );
    }

    return FM_TRANSPORT_OK;
}

int fm_transport_get_page(
    fm_transport_t* transport,
    uint32_t page_id,
    void* page_data,
    size_t size_bytes
) {
    if (transport == nullptr || page_data == nullptr) {
        return FM_TRANSPORT_EINVAL;
    }
    if (size_bytes != kPageBytes) {
        return FM_TRANSPORT_EINVAL;
    }

    std::lock_guard<std::mutex> lock(transport->mutex);

    int rc = send_cmd_locked(
        transport,
        transport->cfg.wire_in_get_pageid,
        transport->cfg.wire_in_get_cmd,
        page_id,
        transport->cfg.op_get,
        kBlocksPerPage
    );
    if (rc != FM_TRANSPORT_OK) {
        return rc;
    }

    auto* bytes = static_cast<unsigned char*>(page_data);
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(transport->cfg.read_timeout_ms);

    while (true) {
        long fp_rc = transport->dev.ReadFromBlockPipeOut(
            transport->cfg.pipe_out_read,
            static_cast<int>(kBlockBytes),
            static_cast<long>(kPageBytes),
            bytes
        );

        if (fp_rc >= 0) {
            if (static_cast<size_t>(fp_rc) != kPageBytes) {
                return set_error_locked(
                    transport,
                    FM_TRANSPORT_EIO,
                    "ReadFromBlockPipeOut short read: expected " + std::to_string(kPageBytes) + " got " +
                        std::to_string(fp_rc)
                );
            }
            break;
        }

        if (fp_rc == okCFrontPanel::Timeout && std::chrono::steady_clock::now() < deadline) {
            std::this_thread::sleep_for(std::chrono::milliseconds(1));
            continue;
        }

        return set_error_locked(
            transport,
            (fp_rc == okCFrontPanel::Timeout) ? FM_TRANSPORT_ETIMEOUT : FM_TRANSPORT_EFRONTPANEL,
            "ReadFromBlockPipeOut failed: " + std::to_string(fp_rc) + " | " + transport->dev.GetLastErrorMessage()
        );
    }

    return FM_TRANSPORT_OK;
}

const char* fm_transport_last_error(const fm_transport_t* transport) {
    if (transport == nullptr) {
        return "transport is null";
    }

    std::lock_guard<std::mutex> lock(transport->mutex);
    return transport->last_error.c_str();
}
