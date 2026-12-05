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
#include <malloc.h>
#include <memory>
#include <new>

// Of the objects of the model, made on the stack, only its symbol table and the class packages it
// holds by pointer are allocated with an alignment, here counted, failing the allocation of a
// given one
static long s_live = 0;  // Not freed
static long s_failAt = -1;  // Allocations before the one failing, or -1
// Bytes allocated by malloc and not freed, such as for the names of instances, where known
static size_t mallocBytes() {
#if defined(__GLIBC__) && (__GLIBC__ > 2 || __GLIBC_MINOR__ >= 33)
    return mallinfo2().uordblks;
#else
    return 0;
#endif
}

void* operator new(std::size_t size, std::align_val_t align) {
    if (s_failAt == 0) {
        s_failAt = -1;
        throw std::bad_alloc{};
    }
    if (s_failAt > 0) --s_failAt;
    const std::size_t alignment = static_cast<std::size_t>(align);
    void* const p = std::aligned_alloc(alignment, (size + alignment - 1) / alignment * alignment);
    if (!p) throw std::bad_alloc{};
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

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    // A model made first makes what the context keeps, such as its thread pool
    { const VM_PREFIX first{contextp.get()}; }
    // Each class package allocated before a failing one is freed, and nothing else was made; and
    // each allocated is freed with the model
    for (long failAt = 0;; ++failAt) {
        const size_t bytes = mallocBytes();
        s_failAt = failAt;
        try {
            const VM_PREFIX top{contextp.get()};
            s_failAt = -1;
            // The symbol table, then at least two class packages, were allocated
            if (failAt < 3) vl_fatal(__FILE__, __LINE__, "", "Too few class packages allocated");
            break;
        } catch (const std::bad_alloc&) {
            if (s_live) vl_fatal(__FILE__, __LINE__, "", "Class package not freed");
            if (mallocBytes() != bytes) vl_fatal(__FILE__, __LINE__, "", "Instance not freed");
        }
    }
    if (s_live) vl_fatal(__FILE__, __LINE__, "", "Class package not freed");
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
