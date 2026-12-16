// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

// A queue or dynamic array that holds nothing allocates nothing, but the one empty deque all
// queues of its element type share, however it is read, copied, moved or emptied; once it holds
// elements it behaves as before

#include <verilated.h>
#include VM_PREFIX_INCLUDE

#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <new>
#include <string>
#include <vector>

// Count heap allocations. Sanitizer runtimes provide their own operator new, so skip the count
// under them.
#if defined(__SANITIZE_THREAD__) || defined(__SANITIZE_ADDRESS__)
#define T_COUNT_ALLOCS 0
#elif defined(__has_feature)
#if __has_feature(thread_sanitizer) || __has_feature(address_sanitizer)
#define T_COUNT_ALLOCS 0
#endif
#endif
#ifndef T_COUNT_ALLOCS
#define T_COUNT_ALLOCS 1
#endif
static std::atomic<size_t> s_allocs{0};
static std::atomic<size_t> s_frees{0};
#if T_COUNT_ALLOCS
void* operator new(std::size_t size) {
    s_allocs.fetch_add(1, std::memory_order_relaxed);
    void* const p = std::malloc(size ? size : 1);
    if (!p) throw std::bad_alloc{};
    return p;
}
void operator delete(void* p) noexcept {
    if (p) s_frees.fetch_add(1, std::memory_order_relaxed);
    std::free(p);
}
void operator delete(void* p, std::size_t) noexcept {
    if (p) s_frees.fetch_add(1, std::memory_order_relaxed);
    std::free(p);
}
#endif

// Classes of handles in queues, one derived
class TBase VL_NOT_FINAL : public VlClass {};
class TDerived final : public TBase {};

// Queues of handles of a class only declared, compared as members of a struct are in a header
// declaring the class only
class t_queue_lazy_Undefined;
bool sameUndefinedQueues(const VlQueue<VlClassRef<t_queue_lazy_Undefined>>& a,
                         const VlQueue<VlClassRef<t_queue_lazy_Undefined>>& b) {
    return a == b && !(a != b) && !(a < b);
}

static int errors = 0;

#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            VL_PRINTF("%%Error: %s:%d: check failed: %s\n", __FILE__, __LINE__, #cond); \
            ++errors; \
        } \
    } while (0)

int main() {
    VM_PREFIX* topp = new VM_PREFIX;
    topp->eval();
    {
        // The first queue of an element type makes the empty deque they share
        const VlQueue<IData> warm;
        const VlQueue<std::string> warmStrs;
        const VlQueue<CData, 4> warmBounded;
        const VlQueue<VlEvent> warmEvents;
    }

    // A queue that held an element, but no longer does
    VlQueue<IData> emptied;
    emptied.push_back(1);
    CHECK(emptied.pop_back() == 1);

    // Empty queues of several kinds, read, copied, moved, assigned and emptied
    const size_t before = s_allocs;
    {
        VlQueue<IData> fromEmptied;
        fromEmptied = std::move(emptied);
        CHECK(fromEmptied.size() == 0);
        // Of events, whose new elements are their own, not copies of a default
        VlQueue<VlEvent> events;
        events.renew(0);
        CHECK(events.size() == 0);
        VlQueue<IData> qs[100];
        VlQueue<std::string> strs[10];
        VlQueue<CData, 4> bounded[10];
        for (const VlQueue<IData>& q : qs) CHECK(q.size() == 0);
        CHECK(strs[3].size() == 0);
        CHECK(bounded[2].size() == 0);
        VlQueue<IData> copy{qs[0]};
        VlQueue<IData> moved{std::move(qs[1])};
        copy = qs[2];
        moved = std::move(qs[3]);
        CHECK(copy == qs[4]);
        CHECK(!(copy < qs[4]));
        CHECK(copy.r_sum() == 0);
        IData seen = 0;
        for (const IData value : moved) seen += value + 1;
        CHECK(seen == 0);
        copy.sort();
        copy.reverse();
        copy.renew(0);
        copy.erase(0);
        CHECK(copy.at(0) == 0);
        CHECK(copy.size() == 0);
    }
    CHECK(!T_COUNT_ALLOCS || s_allocs == before);

    // A queue never made, of handles of a derived class, converted to one of the base class
    {
        // The first queue of each type makes the empty deque they share
        const VlQueue<VlClassRef<TDerived>> warmDerived;
        const VlQueue<VlClassRef<TBase>> warmBased;
        const size_t converting = s_allocs;
        VlQueue<VlClassRef<TDerived>> derived;
        VlQueue<VlClassRef<TBase>> based{std::move(derived)};
        CHECK(based.size() == 0);
        CHECK(!T_COUNT_ALLOCS || s_allocs == converting);
    }
    // Moving elements into a queue never made frees all it allocates, of the source moved too
    {
        const size_t allocs = s_allocs;
        const size_t frees = s_frees;
        {
            VlQueue<IData> source;
            source.push_back(3);
            VlQueue<IData> target;
            target = std::move(source);
            CHECK(target.size() == 1 && target.at(0) == 3);
            CHECK(source.size() == 0);
            // Through a reference, as a move of a variable to itself by name is warned of
            VlQueue<IData>& self = target;
            target = std::move(self);
            CHECK(target.size() == 1);
            // So of the storage itself, which the queue's move also guards
            VlLazyDeque<std::deque<IData, VlRefAlloc<IData>>>& storage = target.privateLazyDeque();
            VlLazyDeque<std::deque<IData, VlRefAlloc<IData>>>& selfStorage = storage;
            storage = std::move(selfStorage);
            CHECK(target.size() == 1);
        }
        CHECK(!T_COUNT_ALLOCS || s_allocs - allocs == s_frees - frees);
    }

    // Queues used as usual
    {
        VlQueue<IData> q;
        q.insert(0, 7);
        q.push_back(9);
        q.push_front(5);
        CHECK(q.size() == 3);
        CHECK(q.at(0) == 5 && q.at(1) == 7 && q.at(2) == 9);
        VlQueue<IData> copy{q};
        CHECK(copy == q);
        VlQueue<IData> moved{std::move(copy)};
        CHECK(moved.size() == 3);
        CHECK(copy.size() == 0);
        moved.atWrite(1) = 8;
        CHECK(moved.r_sum() == 22);
        moved.sort();
        CHECK(moved.at(0) == 5 && moved.at(2) == 9);
        CHECK(moved.pop_front() == 5);
        CHECK(moved.pop_back() == 9);
        moved = VlQueue<IData>{};
        CHECK(moved.size() == 0);
        moved.renew(4);
        CHECK(moved.size() == 4 && moved.at(3) == 0);
        moved.renew_copy(2, q);
        CHECK(moved.size() == 2 && moved.at(1) == 7);
        // An empty range assigned, as DPI copies an empty array back, empties it
        const std::vector<IData> none;
        moved.assign(none.begin(), none.end());
        CHECK(moved.size() == 0);
        VlQueue<std::string> strs;
        strs.push_back("one");
        VlQueue<std::string> strsCopy;
        strsCopy = strs;
        CHECK(strsCopy.size() == 1 && strsCopy.at(0) == "one");
    }

    topp->final();
    VL_DO_DANGLING(delete topp, topp);
    if (errors) return 10;
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
