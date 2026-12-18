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

#include <atomic>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include VM_PREFIX_INCLUDE

static std::atomic<uint64_t> s_compares{0};  // Comparisons of Key, atomic for the threads

struct Key final {
    int m_value = 0;
    bool operator<(const Key& rhs) const {
        s_compares.fetch_add(1, std::memory_order_relaxed);
        return m_value < rhs.m_value;
    }
};

static int s_errors = 0;

static void check(const char* what, size_t size, uint64_t compares, uint64_t bound) {
#ifdef _GLIBCXX_DEBUG
    // Debug iterators cannot be kept, so each step finds its element
    return;
#endif
    if (compares > bound) {
        VL_PRINTF("%%Error: %s of %zu elements compared %" PRIu64 " keys, more than %" PRIu64 "\n",
                  what, size, compares, bound);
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
        // Forward as a foreach loop steps, reading each element after stepping to the next
        sum = 0;
        count = 0;
        s_compares = 0;
        bool more = array.first(key);
        while (more) {
            const Key index = key;
            more = array.next(key);
            sum += array.at(index);
            ++count;
        }
        if (count != size || sum != static_cast<long>(size) * (size - 1) / 2) {
            VL_PRINTF("%%Error: foreach visited %d summing %ld\n", count, sum);
            ++s_errors;
        }
        check("Walking as foreach", size, s_compares, 8ULL * size);
        // Forward as a foreach loop steps with a cursor
        sum = 0;
        count = 0;
        s_compares = 0;
        VlAssocCursor cursor;
        more = array.first(key, cursor);
        while (more) {
            const Key index = key;
            more = array.next(key, cursor);
            sum += array.at(index);
            ++count;
        }
        if (count != size || sum != static_cast<long>(size) * (size - 1) / 2) {
            VL_PRINTF("%%Error: cursor foreach visited %d summing %ld\n", count, sum);
            ++s_errors;
        }
        check("Walking as foreach with a cursor", size, s_compares, 8ULL * size);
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
    // String keys, compared for being the same element by ==
    {
        VlAssocArray<std::string, int> array;
        for (int i = 0; i < 64; ++i) array.atWrite("component_" + std::to_string(i)) = i;
        long sum = 0;
        int count = 0;
        std::string key;
        if (array.first(key)) {
            do {
                if (array.exists(key)) sum += array.at(key);
                ++count;
            } while (array.next(key));
        }
        if (count != 64 || sum != 64L * 63 / 2) {
            VL_PRINTF("%%Error: string walk visited %d summing %ld\n", count, sum);
            ++s_errors;
        }
        if (array.exists("component_") || array.at("component_6") != 6) {
            VL_PRINTF("%%Error: string key prefix found\n");
            ++s_errors;
        }
    }
    // The element stepped to is not shared with a copy, nor kept by an array assigned another,
    // and an index before the first element is not looked for before it
    {
        VlAssocArray<Key, int> array;
        for (int i = 0; i < 16; ++i) array.atWrite(Key{i * 3}) = i;
        Key key;
        array.first(key);
        const VlAssocArray<Key, int> copy{array};
        array.atWrite(key) = -1;
        if (copy.at(key) != 0) {
            VL_PRINTF("%%Error: copy read %d\n", copy.at(key));
            ++s_errors;
        }
        VlAssocArray<Key, int> other;
        for (int i = 0; i < 16; ++i) other.atWrite(Key{i * 3}) = 100;
        other.first(key);
        other.next(key);
        other = copy;
        if (other.at(Key{3}) != 1) {
            VL_PRINTF("%%Error: assigned array read %d\n", other.at(Key{3}));
            ++s_errors;
        }
        array.first(key);
        if (array.exists(Key{-3}) || array.at(Key{-3}) != 0) {
            VL_PRINTF("%%Error: index before the first element found\n");
            ++s_errors;
        }
    }
    // Clearing an array, or assigning a smaller one to it, forgets the element stepped to
    {
        VlAssocArray<Key, int> array;
        for (int i = 0; i < 16; ++i) array.atWrite(Key{i * 3}) = i;
        Key key;
        array.first(key);
        for (int i = 0; i < 5; ++i) array.next(key);
        array.clear();
        if (array.exists(Key{15}) || array.at(Key{15}) != 0) {
            VL_PRINTF("%%Error: cleared array found its element\n");
            ++s_errors;
        }
        for (int i = 0; i < 16; ++i) array.atWrite(Key{i * 3}) = i;
        array.first(key);
        for (int i = 0; i < 5; ++i) array.next(key);
        VlAssocArray<Key, int> small;
        small.atWrite(Key{100}) = 1;
        array = small;
        if (array.exists(Key{15}) || array.at(Key{15}) != 0) {
            VL_PRINTF("%%Error: assigned array found an element of its own\n");
            ++s_errors;
        }
    }
    // Loops on several threads stepping through one array, which they only read, as with
    // --threads, keep the element stepped to without a race (checked by the sanitizer builds)
    {
        VlAssocArray<Key, int> array;
        for (int i = 0; i < 256; ++i) array.atWrite(Key{i * 3}) = i;
        std::vector<long> sums(4, 0);
        std::vector<std::thread> threads;
        for (size_t t = 0; t < sums.size(); ++t) {
            threads.emplace_back([&array, &sums, t]() {
                for (int pass = 0; pass < 50; ++pass) {
                    Key key;
                    if (array.first(key)) {
                        do {
                            if (array.exists(key)) sums[t] += array.at(key);
                        } while (array.next(key));
                    }
                }
            });
        }
        for (std::thread& thread : threads) thread.join();
        for (const long sum : sums) {
            if (sum != 50L * 256 * 255 / 2) {
                VL_PRINTF("%%Error: thread summed %ld\n", sum);
                ++s_errors;
            }
        }
    }
    if (s_errors) return 1;
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
