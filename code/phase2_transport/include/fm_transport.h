#ifndef FM_TRANSPORT_H
#define FM_TRANSPORT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct fm_transport fm_transport_t;

typedef struct fm_transport_config {
    const char* serial;
    uint32_t page_bytes;
    uint32_t block_bytes;
    int wire_in_control;
    int wire_in_pageid;
    int wire_in_cmd;
    int wire_in_get_pageid;
    int wire_in_get_cmd;
    int pipe_in_write;
    int pipe_out_read;
    uint32_t op_put;
    uint32_t op_get;
    uint32_t read_timeout_ms;
    uint32_t reset_pulse_ms;
} fm_transport_config_t;

enum {
    FM_TRANSPORT_PAGE_BYTES = 4096,
    FM_TRANSPORT_BLOCK_BYTES = 512,
    FM_TRANSPORT_BLOCKS_PER_PAGE = FM_TRANSPORT_PAGE_BYTES / FM_TRANSPORT_BLOCK_BYTES,
    FM_TRANSPORT_OK = 0,
    FM_TRANSPORT_EINVAL = -22,
    FM_TRANSPORT_EIO = -5,
    FM_TRANSPORT_ETIMEOUT = -110,
    FM_TRANSPORT_EOPEN = -1001,
    FM_TRANSPORT_EFRONTPANEL = -1002
};

void fm_transport_default_config(fm_transport_config_t* cfg);

int fm_transport_open(fm_transport_t** out_transport, const fm_transport_config_t* cfg);

void fm_transport_close(fm_transport_t* transport);

const char* fm_transport_last_open_error(void);

int fm_transport_reset(fm_transport_t* transport);

int fm_transport_put_page(
    fm_transport_t* transport,
    uint32_t page_id,
    const void* page_data,
    size_t size_bytes
);

int fm_transport_get_page(
    fm_transport_t* transport,
    uint32_t page_id,
    void* page_data,
    size_t size_bytes
);

const char* fm_transport_last_error(const fm_transport_t* transport);

#ifdef __cplusplus
}
#endif

#endif
