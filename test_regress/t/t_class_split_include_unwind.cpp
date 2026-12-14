// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Copyright 2026 by Wilson Snyder. This program is free software; you can
// redistribute it and/or modify it under the terms of either the GNU
// Lesser General Public License Version 3 or the Perl Artistic License
// Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#include "verilated.h"

#include VM_PREFIX_INCLUDE

#include <cstdlib>
#include <cstring>
#include <memory>
#include <new>

#if defined(__SANITIZE_ADDRESS__)
#define T_ASAN 1
#elif defined(__has_feature)
#if __has_feature(address_sanitizer)
#define T_ASAN 1
#endif
#endif
#ifdef T_ASAN
#include <sanitizer/lsan_interface.h>
#endif

// Of the objects of the model, made on the stack, only its symbol table and the class packages it
// holds by pointer are allocated with an alignment, here counted, failing the allocation of a
// given one
static long s_live = 0;  // Not freed
static long s_failAt = -1;  // Allocations before the one failing, or -1
// Aligned allocations still to be made before failing one without an alignment, or -1
static long s_alignedNeeded = -1;
void* operator new(std::size_t size, std::align_val_t align) {
    if (s_failAt == 0) {
        s_failAt = -1;
        throw std::bad_alloc{};
    }
    if (s_failAt > 0) --s_failAt;
    if (s_alignedNeeded > 0) --s_alignedNeeded;
    const std::size_t alignment = static_cast<std::size_t>(align);
    const std::size_t rounded = (size + alignment - 1) / alignment * alignment;
    void* const p = std::aligned_alloc(alignment, rounded);
    if (!p) throw std::bad_alloc{};
    // Garbage, so freeing a pointer never set to an allocation fails
    std::memset(p, 0xa5, rounded);
    ++s_live;
    return p;
}
void operator delete(void* p, std::align_val_t) noexcept {
    if (!p) return;
    --s_live;
    std::free(p);
}
void operator delete(void* p, std::size_t, std::align_val_t) noexcept {
    operator delete(p, std::align_val_t{});
}

// Once the symbol table and class packages are allocated, failing a given later allocation without
// an alignment, as when making the instances
static long s_plainFailAt = -1;  // Allocations without an alignment before the one failing
static long s_plainLive = 0;  // Allocations without an alignment not freed
void* operator new(std::size_t size) {
    if (s_alignedNeeded == 0 && s_plainFailAt >= 0 && s_plainFailAt-- == 0) {
        throw std::bad_alloc{};
    }
    void* const p = std::malloc(size ? size : 1);
    if (!p) throw std::bad_alloc{};
    ++s_plainLive;
    return p;
}
void operator delete(void* p) noexcept {
    if (!p) return;
    --s_plainLive;
    std::free(p);
}
void operator delete(void* p, std::size_t) noexcept { operator delete(p); }

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    // A model made first makes what the context keeps, such as its thread pool
    { const VM_PREFIX first{contextp.get()}; }
    // What the instances made before a failure made is not freed then, so leak checking is off
    // while construction fails
#ifdef T_ASAN
    __lsan_disable();
#endif
    // Each class package allocated before a failing one is freed, and each allocated is freed
    // with the model
    long aligned = 0;  // Aligned allocations of a model
    for (long failAt = 0;; ++failAt) {
        s_failAt = failAt;
        try {
            const VM_PREFIX top{contextp.get()};
            s_failAt = -1;
            // The symbol table, then at least two class packages, were allocated
            if (failAt < 3) vl_fatal(__FILE__, __LINE__, "", "Too few class packages allocated");
            aligned = failAt;
            break;
        } catch (const std::bad_alloc&) {}
        if (s_live) vl_fatal(__FILE__, __LINE__, "", "Class package not freed");
    }
    if (s_live) vl_fatal(__FILE__, __LINE__, "", "Class package not freed");
    // The class packages are destroyed and freed when making an instance fails, including after
    // the top one, unless the symbol table was made and the model, failing later, leaks it whole
    for (long plainFailAt = 0;; ++plainFailAt) {
        const long live = s_live;
        s_alignedNeeded = aligned;
        s_plainFailAt = plainFailAt;
        try {
            const VM_PREFIX top{contextp.get()};
            break;
        } catch (const std::bad_alloc&) {}
        const long leaked = s_live - live;
        if (leaked && leaked != aligned) {
            vl_fatal(__FILE__, __LINE__, "", "Class package not freed");
        }
    }
    s_alignedNeeded = -1;
    s_plainFailAt = -1;
#ifdef T_ASAN
    __lsan_enable();
#endif
    // What the class packages' static members hold once evaluated is freed with the model, after
    // a first evaluation makes what the context keeps
    {
        VM_PREFIX top{contextp.get()};
        top.eval();
    }
    const long live = s_live;
    const long plainLive = s_plainLive;
    {
        VM_PREFIX top{contextp.get()};
        top.eval();
    }
    if (s_live != live || s_plainLive != plainLive) {
        vl_fatal(__FILE__, __LINE__, "", "Class package not destroyed");
    }
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
