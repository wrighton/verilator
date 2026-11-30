// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Allocations are filled with non-zero bytes, so the model is built in storage that is not zero

#include <cstddef>
#include <cstdlib>
#include <cstring>
#include <new>

static void* allocFilled(std::size_t size, std::size_t align) {
    // A multiple of the alignment, as aligned_alloc requires
    const std::size_t rounded = (size + align - 1) / align * align;
    void* const ptr = align > alignof(std::max_align_t) ? std::aligned_alloc(align, rounded)
                                                        : std::malloc(rounded);
    if (!ptr) throw std::bad_alloc{};
    std::memset(ptr, 0xa5, size);
    return ptr;
}

void* operator new(std::size_t size) { return allocFilled(size, 1); }
void* operator new[](std::size_t size) { return allocFilled(size, 1); }
void operator delete(void* ptr) noexcept { std::free(ptr); }
void operator delete[](void* ptr) noexcept { std::free(ptr); }
void operator delete(void* ptr, std::size_t) noexcept { std::free(ptr); }
void operator delete[](void* ptr, std::size_t) noexcept { std::free(ptr); }
#ifdef __cpp_aligned_new
void* operator new(std::size_t size, std::align_val_t align) {
    return allocFilled(size, static_cast<std::size_t>(align));
}
void* operator new[](std::size_t size, std::align_val_t align) {
    return allocFilled(size, static_cast<std::size_t>(align));
}
void operator delete(void* ptr, std::align_val_t) noexcept { std::free(ptr); }
void operator delete[](void* ptr, std::align_val_t) noexcept { std::free(ptr); }
void operator delete(void* ptr, std::size_t, std::align_val_t) noexcept { std::free(ptr); }
void operator delete[](void* ptr, std::size_t, std::align_val_t) noexcept { std::free(ptr); }
#endif
