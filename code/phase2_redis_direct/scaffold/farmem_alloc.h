#ifndef FARMEM_ALLOC_H
#define FARMEM_ALLOC_H

#include <stddef.h>
#include <stdint.h>

typedef struct farmem_stats {
    uint64_t faults_total;
    uint64_t faults_get;
    uint64_t faults_zero;
    uint64_t faults_wp;
    uint64_t evictions;
    uint64_t puts;
    uint64_t bytes_get;
    uint64_t bytes_put;
    uint64_t prefetched_pages;
    size_t resident_cap_pages;
    size_t reserve_pages;
    size_t high_watermark;
    size_t prefetch_pages;
    size_t arena_pages;
    int handler_failed;
    int use_fpga_io;
    int writeprotect_enabled;
} farmem_stats_t;

void* farmem_malloc(size_t size);
void* farmem_calloc(size_t nmemb, size_t size);
void* farmem_realloc(void* ptr, size_t size);
void farmem_free(void* ptr);
size_t farmem_usable_size(void* ptr);
int farmem_reset_stats(void);
int farmem_get_stats(farmem_stats_t* out_stats);

#endif
