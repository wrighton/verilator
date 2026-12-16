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

// A queue or dynamic array that holds nothing allocates nothing, however it is read, copied or
// emptied; once it holds elements it behaves as before

#include <verilated.h>
#include VM_PREFIX_INCLUDE

#include <cstdio>
#include <cstdlib>
#include <new>
#include <string>

static size_t s_allocs = 0;

void* operator new(size_t size) {
    ++s_allocs;
    void* const p = std::malloc(size ? size : 1);
    if (!p) throw std::bad_alloc{};
    return p;
}
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, size_t) noexcept { std::free(p); }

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
        // Reading an empty queue the first time may set up what all such reads share
        VlQueue<IData> warm;
        CHECK(warm.r_sum() == 0);
    }

    // Empty queues of several kinds, read, copied, moved, assigned and emptied
    const size_t before = s_allocs;
    {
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
    CHECK(s_allocs == before);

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
