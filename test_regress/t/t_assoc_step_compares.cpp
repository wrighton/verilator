// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Stepping through an associative array with first() and next(), or last() and prev(), and
// reading each element stepped to with exists() and its index, as UVM walks the children of a
// component, compares a bounded number of keys for each element, whatever the array's size

#include "verilated.h"

#include <memory>

#include VM_PREFIX_INCLUDE

static uint64_t s_compares = 0;  // Comparisons of Key

struct Key final {
    int m_value = 0;
    bool operator<(const Key& rhs) const {
        ++s_compares;
        return m_value < rhs.m_value;
    }
};

static int s_errors = 0;

static void check(const char* what, size_t size, uint64_t compares, uint64_t bound) {
    if (compares > bound) {
        VL_PRINTF("%%Error: %s of %zu elements compared %llu keys, more than %llu\n", what, size,
                  static_cast<unsigned long long>(compares),
                  static_cast<unsigned long long>(bound));
        ++s_errors;
    }
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    for (const int size : {64, 4096}) {
        VlAssocArray<Key, int> array;
        for (int i = 0; i < size; ++i) array.atWrite(Key{i * 3}) = i;
        // Forward, reading each element as UVM's get_child does
        long sum = 0;
        int count = 0;
        Key key;
        s_compares = 0;
        if (array.first(key)) {
            do {
                if (array.exists(key)) sum += array.at(key);
                ++count;
            } while (array.next(key));
        }
        if (count != size || sum != static_cast<long>(size) * (size - 1) / 2) {
            VL_PRINTF("%%Error: forward visited %d summing %ld\n", count, sum);
            ++s_errors;
        }
        check("Walking forward", size, s_compares, 8ULL * size);
        // Backward
        count = 0;
        s_compares = 0;
        if (array.last(key)) {
            do {
                if (array.exists(key)) ++count;
            } while (array.prev(key));
        }
        if (count != size) {
            VL_PRINTF("%%Error: backward visited %d\n", count);
            ++s_errors;
        }
        check("Walking backward", size, s_compares, 8ULL * size);
    }
    if (s_errors) return 1;
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
