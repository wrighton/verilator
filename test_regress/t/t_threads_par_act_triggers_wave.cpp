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

// Generated header
#include VM_PREFIX_INCLUDE
// General headers
#include "verilated.h"
#include "verilated_threads.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <thread>

static std::atomic<bool> s_finished{false};
static std::atomic<bool> s_released{false};
static std::atomic<bool> s_workerBusy{false};
static std::atomic<bool> s_workerDone{false};
static std::atomic<bool> s_leafStarted{false};
static VlThreadPool* s_poolp = nullptr;
static std::thread::id s_ran[2];

#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            std::printf("%%Error: %s:%d: CHECK failed: %s\n", __FILE__, __LINE__, #cond); \
            std::exit(1); \
        } \
    } while (0)

static void spinUntil(const std::atomic<bool>& flag) {
    while (!flag.load(std::memory_order_acquire)) std::this_thread::yield();
}
static void record0(VlSelfP) { s_ran[0] = std::this_thread::get_id(); }
static void record1(VlSelfP) { s_ran[1] = std::this_thread::get_id(); }
static void blockUntilReleased(VlSelfP) {
    s_workerBusy.store(true, std::memory_order_release);
    spinUntil(s_released);
}
static void markWorkerDone(VlSelfP) { s_workerDone.store(true, std::memory_order_release); }
static void waitLeafStarted(VlSelfP) {
    s_ran[0] = std::this_thread::get_id();
    spinUntil(s_leafStarted);
}
static void startLeafSlowly(VlSelfP) {
    s_ran[1] = std::this_thread::get_id();
    s_leafStarted.store(true, std::memory_order_release);
    std::this_thread::sleep_for(std::chrono::milliseconds{50});
}
static void runNested(VlSelfP) {
    const VlExecFnp fns[] = {&record0, &record1};
    s_poolp->runParallel(2, fns, nullptr);
    CHECK(s_ran[0] == std::this_thread::get_id());
    CHECK(s_ran[1] == std::this_thread::get_id());
    markWorkerDone(nullptr);
}
static void resetFlags() {
    s_released = false;
    s_workerBusy = false;
    s_workerDone = false;
    s_leafStarted = false;
    s_ran[0] = s_ran[1] = std::thread::id{};
}

int main(int argc, char** argv) {
    // Fail rather than hang if a wave waits forever
    std::thread{[] {
        for (int i = 0; i < 600 && !s_finished; ++i) {
            std::this_thread::sleep_for(std::chrono::milliseconds{100});
        }
        if (!s_finished) {
            std::printf("%%Error: Timeout; runParallel did not return\n");
            std::fflush(stdout);
            std::_Exit(1);
        }
    }}.detach();

    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->threads(2);
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    s_poolp = static_cast<VlThreadPool*>(contextp->threadPoolp());
    CHECK(s_poolp->numThreads() == 1);
    const std::thread::id mainId = std::this_thread::get_id();

    // Test: a single task runs on the caller
    {
        resetFlags();
        const VlExecFnp fns[] = {&record0};
        s_poolp->runParallel(1, fns, nullptr);
        CHECK(s_ran[0] == mainId);
    }
    // Test: a wave completes while its worker is busy waiting on the caller
    {
        resetFlags();
        s_poolp->workerp(0)->addTask(&blockUntilReleased, nullptr);
        spinUntil(s_workerBusy);
        const VlExecFnp fns[] = {&record0, &record1};
        s_poolp->runParallel(2, fns, nullptr);
        CHECK(s_ran[0] == mainId);
        CHECK(s_ran[1] == mainId);
        s_released.store(true, std::memory_order_release);
        s_poolp->workerp(0)->addTask(&markWorkerDone, nullptr);
        spinUntil(s_workerDone);
    }
    // Test: the caller waits for a task an idle worker started
    {
        resetFlags();
        const VlExecFnp fns[] = {&waitLeafStarted, &startLeafSlowly};
        s_poolp->runParallel(2, fns, nullptr);
        CHECK(s_ran[0] == mainId);
        CHECK(s_ran[1] != mainId);
    }
    // Test: a wave started on a pool worker runs on that worker
    {
        resetFlags();
        s_poolp->workerp(0)->addTask(&runNested, nullptr);
        spinUntil(s_workerDone);
    }

    topp->clk = 0;
    while (contextp->time() < 1000 && !contextp->gotFinish()) {
        topp->eval();
        topp->clk = !topp->clk;
        contextp->timeInc(5);
    }
    CHECK(contextp->gotFinish());
    topp->final();
    s_finished = true;
    return 0;
}
