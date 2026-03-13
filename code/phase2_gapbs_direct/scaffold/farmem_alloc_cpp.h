#pragma once

#include <cstddef>
#include <new>
#include <type_traits>

extern "C" {
#include "farmem_alloc.h"
}

template <typename T>
inline void gapbs_default_construct_n(T* ptr, std::size_t n, std::true_type) {
    (void)ptr;
    (void)n;
}

template <typename T>
inline void gapbs_default_construct_n(T* ptr, std::size_t n, std::false_type) {
    for (std::size_t i = 0; i < n; ++i) {
        ::new (static_cast<void*>(ptr + i)) T();
    }
}

template <typename T>
inline T* gapbs_farmem_alloc_array(std::size_t n) {
    if (n == 0) {
        return nullptr;
    }
    void* raw = farmem_malloc(sizeof(T) * n);
    if (raw == nullptr) {
        throw std::bad_alloc();
    }
    T* ptr = static_cast<T*>(raw);
    gapbs_default_construct_n(ptr, n, typename std::is_trivially_default_constructible<T>::type{});
    return ptr;
}

template <typename T>
inline void gapbs_farmem_free_array(T* ptr) noexcept {
    static_assert(std::is_trivially_destructible<T>::value,
                  "GAPBS farmem array free requires trivially destructible types");
    farmem_free(ptr);
}
