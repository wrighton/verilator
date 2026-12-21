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

// A multithreaded hierarchical model whose hierarchical blocks run on leased pool workers: every
// block's DPI call happens exactly once per edge with its expected inputs, all outputs follow a
// reference recurrence, process-owned random state survives a fork and timed resumption, and a
// VPI force and release reach every block. With +check_stop, an error below the error limit is
// reported and a following $fatal still stops. Which worker runs a block is not checked, and
// per-thread state (thread_locals, random state of no process) is not expected to be stable.

#include "verilated.h"
#include "verilated_threads.h"
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE
#include "svdpi.h"

#include <array>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <set>
#include <string>
#include <thread>
#include <vector>

#define CHECK(cond) \
    do { \
        if (VL_UNLIKELY(!(cond))) { \
            std::printf("%%Error: %s:%d: CHECK(%s) failed\n", __FILE__, __LINE__, #cond); \
            std::fflush(stdout); \
            std::abort(); \
        } \
    } while (0)

using U = uint32_t;
static constexpr unsigned COUNT = 24;  // Hierarchical blocks
static constexpr unsigned STEPS = 24;

static std::array<std::atomic<unsigned>, COUNT> s_calls{};
static std::array<std::thread::id, COUNT> s_tid{};
static std::array<U, COUNT> s_old{};
static std::array<U, COUNT> s_inputs{};
// A process explicitly associated with each block, never entered by two threads at once
static std::array<VlProcessRef, COUNT> s_logical{};
static std::array<std::array<U, STEPS>, COUNT> s_reference{};
static unsigned s_step = 0;

static VlRNG s_parent;  // Seeded from the state after srandom()
static VlRNG s_child;  // Seeded from the state the forked process starts with
static VlProcess* s_pap = nullptr;
static VlProcess* s_chp = nullptr;
static U s_p0 = 0;
static U s_p1 = 0;
static U s_c0 = 0;
static U s_c1 = 0;
static std::vector<int> s_order;

extern "C" void observe_rng(int tag, const char* state, U x) {
    VlProcess* const p = VlProcess::currentp();
    CHECK(p);
    if (tag == 0) {
        s_pap = p;
        s_parent.set_randstate(state);
    }
    if (tag == 2) {
        s_chp = p;
        CHECK(s_chp != s_pap);
        s_child.set_randstate(state);
    }
    const bool sub = tag >= 2 && tag <= 5;
    CHECK(p == (sub ? s_chp : s_pap));
    VlRNG& r = sub ? s_child : s_parent;
    if (tag == 1) CHECK(x == (s_p0 = static_cast<U>(r.rand64())));
    if (tag == 9) {
        CHECK(x == s_p0);
        r.set_randstate(state);
    }
    if (tag == 3) CHECK(x == (s_c0 = static_cast<U>(r.rand64())));
    if (tag == 4) CHECK(x == s_c0);
    if (tag == 5) CHECK(x == (s_c1 = static_cast<U>(r.rand64())));
    if (tag == 6) CHECK(x == s_p0);
    if (tag == 7) CHECK(x == (s_p1 = static_cast<U>(r.rand64())));
    if (tag == 8) CHECK(x == s_p1);
    CHECK(p->randstate() == state);
    CHECK(r.get_randstate() == state);
    s_order.push_back(tag);
}

// Inputs are all set before eval, and each block writes only its own slots
extern "C" void observe_lane(U id, U x, U before) {
    CHECK(id < COUNT);
    CHECK(s_calls[id].fetch_add(1) == 0);
    CHECK(before == s_old[id]);
    CHECK(x == s_inputs[id]);
    s_tid[id] = std::this_thread::get_id();
    CHECK(!VlProcess::currentp());
    {
        const VlProcessCurrentGuard guard{s_logical[id].get()};
        CHECK(VlProcess::currentp() == s_logical[id].get());
        CHECK(VL_RANDOM_I() == s_reference[id][s_step]);
    }
    CHECK(!VlProcess::currentp());
}

// Index of the worker an uncontended borrower would get next, leaving the pool as it was
static size_t peekFreeWorker(VlThreadPool& pool) {
    std::vector<size_t> batch{pool.assignWorkerIndex()};
    const size_t index = batch[0];
    pool.freeWorkerIndexes(batch);
    CHECK(batch.empty());
    return index;
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->threads(3);
    contextp->useNumaAssign(false);
    contextp->randSeed(17719);
    contextp->commandArgs(argc, argv);
    CHECK(contextp->fatalOnError());
    const char* const stopArgp = contextp->commandArgsPlusMatch("check_stop");
    const bool checkStop = stopArgp && stopArgp[0];

    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), ""}};
    VlThreadPool* const poolp = static_cast<VlThreadPool*>(contextp->threadPoolp());
    CHECK(poolp->numThreads() == 2);

    topp->clk = 0;
    topp->bad = 0;
    topp->data = 0;
    topp->eval();
    CHECK(!contextp->gotError());

    std::string name = "t.tap";
    vpiHandle const tap = vpi_handle_by_name(&name[0], nullptr);
    CHECK(tap);
    const auto write = [&](int flags, int value) {
        s_vpi_value v{};
        v.format = vpiIntVal;
        v.value.integer = value;
        VerilatedVpi::clearEvalNeeded();
        vpi_put_value(tap, &v, nullptr, flags);
        CHECK(VerilatedVpi::evalNeeded());
    };

    for (unsigned id = 0; id < COUNT; ++id) {
        const U seed = 931U + id;
        s_logical[id] = std::make_shared<VlProcess>();
        s_logical[id]->srandom(seed);
        VlRNG want;
        want.set_randstate(s_logical[id]->randstate());
        for (U& x : s_reference[id]) x = static_cast<U>(want.rand64());
    }

    unsigned threaded = 0;
    unsigned headChanges = 0;
    for (unsigned step = 1; step <= STEPS; ++step) {
        s_step = step - 1;
        contextp->time(step);
        topp->data = (step * 0x2456a1U) & ~1U;
        if (step == 3) write(vpiForceFlag, 1);
        if (step == 7) write(vpiReleaseFlag, 0);
        const U forced = (step >= 3 && step < 7) ? 1U : 0U;
        for (unsigned i = 0; i < COUNT; ++i)
            s_inputs[i] = (topp->data ^ (0x10203040U * i)) ^ forced;
        topp->eval();
        CHECK(!VlProcess::currentp());
        for (unsigned i = 0; i < COUNT; ++i) CHECK(s_calls[i].load() == 0);
        const size_t headBefore = peekFreeWorker(*poolp);
        topp->clk = !topp->clk;
        topp->eval();
        const size_t headAfter = peekFreeWorker(*poolp);
        headChanges += headBefore != headAfter;
        std::set<std::thread::id> active;
        for (unsigned i = 0; i < COUNT; ++i) {
            CHECK(s_calls[i].exchange(0) == 1);
            active.insert(s_tid[i]);
            s_old[i] = ((s_old[i] ^ s_inputs[i]) * 0x0019660dU) + i + 0x3c6ef35fU;
            CHECK(topp->lanes[i] == s_old[i]);
        }
        // Both leased workers and the caller ran blocks, so the order check below is not vacuous
        threaded += active.size() == 3;
        CHECK(!contextp->gotError());
        CHECK(!contextp->gotFinish());
    }
    CHECK(s_order == std::vector<int>({0, 1, 9, 2, 3, 6, 7, 4, 5, 8}));
    CHECK(topp->rng_result == (s_p1 ^ s_c1));
    // The +check_stop build evaluates serially, so that $fatal runs on the calling thread
    if (!checkStop) CHECK(threaded == STEPS);
    CHECK(vpi_release_handle(tap));

    if (checkStop) {
        contextp->time(STEPS + 1);
        topp->bad = 1;
        topp->eval();
        CHECK(false && "$fatal did not stop");
    }

    // Each evaluation returns its batch of workers in the order it took them, so with no other
    // borrower the pool offers the same worker first before and after every evaluation
    CHECK(headChanges == 0);

    topp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
