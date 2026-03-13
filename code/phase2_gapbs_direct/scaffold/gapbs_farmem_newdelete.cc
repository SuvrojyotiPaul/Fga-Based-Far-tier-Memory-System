#include <cstddef>
#include <new>

extern "C" {
#include "farmem_alloc.h"
}

void* operator new(std::size_t size) {
    void* p = farmem_malloc(size);
    if (p == nullptr) {
        throw std::bad_alloc();
    }
    return p;
}

void* operator new[](std::size_t size) {
    void* p = farmem_malloc(size);
    if (p == nullptr) {
        throw std::bad_alloc();
    }
    return p;
}

void* operator new(std::size_t size, const std::nothrow_t&) noexcept {
    return farmem_malloc(size);
}

void* operator new[](std::size_t size, const std::nothrow_t&) noexcept {
    return farmem_malloc(size);
}

void operator delete(void* ptr) noexcept {
    farmem_free(ptr);
}

void operator delete[](void* ptr) noexcept {
    farmem_free(ptr);
}

void operator delete(void* ptr, std::size_t) noexcept {
    farmem_free(ptr);
}

void operator delete[](void* ptr, std::size_t) noexcept {
    farmem_free(ptr);
}

void operator delete(void* ptr, const std::nothrow_t&) noexcept {
    farmem_free(ptr);
}

void operator delete[](void* ptr, const std::nothrow_t&) noexcept {
    farmem_free(ptr);
}

