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

// Worker index leases of the thread pool, as hierarchical schedules take and return them: each
// index taken is free and in range, a batch is returned only after all its work finished, every
// task runs exactly once, and the pool ends with all its workers free. Nested and concurrent
// borrowers may get any free workers. Only an uncontended borrower gets a fixed order back.

#include "verilated.h"
#include "verilated_threads.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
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

static constexpr unsigned MAX_WORKERS = 16;
using Batch = std::vector<size_t>;

static unsigned s_nWorkers = 0;  // Workers of the pool under test
static std::array<std::atomic<unsigned>, MAX_WORKERS> s_owner{};  // Borrower holding each index
static std::array<std::atomic<unsigned>, MAX_WORKERS> s_running{};  // Index running a task
static std::atomic<unsigned> s_ran{0};  // Tasks run
static std::atomic<unsigned> s_nested{0};  // Nested waves run

struct Wave;
struct Job final {
    Wave* m_wavep;
    unsigned m_lane;  // Thread of the schedule
    unsigned m_index;  // Worker index it was dispatched to
    unsigned m_owner;  // Borrower id
    bool m_nest;  // Run a nested wave from inside this task
    uint64_t m_result;
    std::thread::id m_tid;
};
struct Wave final {
    VlThreadPool* m_poolp;
    VlScheduleProgress<MAX_WORKERS> m_progress;
    std::array<Job, MAX_WORKERS> m_jobs;
    std::array<std::atomic<unsigned>, MAX_WORKERS> m_fired{};
};

static Batch take(VlThreadPool& pool, unsigned n, unsigned owner) {
    Batch batch;
    for (unsigned i = 0; i < n; ++i) {
        const size_t index = pool.assignWorkerIndex();
        CHECK(index < s_nWorkers);
        CHECK(s_owner[index].exchange(owner) == 0);
        batch.push_back(index);
    }
    return batch;
}

static void give(VlThreadPool& pool, Batch& batch, unsigned owner) {
    for (const size_t index : batch) {
        CHECK(s_running[index] == 0);
        CHECK(s_owner[index].exchange(0) == owner);
    }
    pool.freeWorkerIndexes(batch);
    CHECK(batch.empty());
}

static Batch wave(VlThreadPool& pool, unsigned n, unsigned owner, bool nest);

static void jobTask(void* argp) {
    Job& job = *static_cast<Job*>(argp);
    Wave& w = *job.m_wavep;
    CHECK(w.m_fired[job.m_lane].fetch_add(1) == 0);
    CHECK(s_owner[job.m_index] == job.m_owner);
    CHECK(s_running[job.m_index].exchange(1) == 0);
    if (job.m_nest) {
        wave(*w.m_poolp, 2, job.m_owner + 1000000, false);
        ++s_nested;
    }
    // Each lane depends on the one before, as threads of a schedule do
    if (job.m_lane) w.m_progress.waitFor(job.m_lane - 1, 1);
    job.m_tid = std::this_thread::get_id();
    job.m_result
        = (job.m_lane ? w.m_jobs[job.m_lane - 1].m_result : 0) + job.m_owner + job.m_index + 1;
    w.m_progress.publish(job.m_lane, 1);
    ++s_ran;
    CHECK(s_owner[job.m_index] == job.m_owner);
    CHECK(s_running[job.m_index].exchange(0) == 1);
    w.m_progress.done(job.m_lane);
}

// Take 'n' workers, run one dependent task on each, join them all, then return the batch
static Batch wave(VlThreadPool& pool, unsigned n, unsigned owner, bool nest) {
    Wave w{};
    w.m_poolp = &pool;
    Batch batch = take(pool, n, owner);
    const Batch taken = batch;
    w.m_progress.start();
    for (unsigned i = 0; i < n; ++i) {
        w.m_jobs[i] = Job{&w, i, static_cast<unsigned>(batch[i]), owner, nest && i == 0, 0, {}};
        pool.workerp(static_cast<int>(batch[i]))->addTaskFast(jobTask, &w.m_jobs[i]);
    }
    uint64_t sum = 0;
    for (unsigned i = 0; i < n; ++i) {
        w.m_progress.waitDone(i);
        sum += owner + batch[i] + 1;
        CHECK(w.m_jobs[i].m_result == sum);
        for (unsigned j = 0; j < i; ++j) CHECK(w.m_jobs[j].m_tid != w.m_jobs[i].m_tid);
    }
    for (unsigned i = 0; i < MAX_WORKERS; ++i) CHECK(w.m_fired[i] == (i < n ? 1U : 0U));
    give(pool, batch, owner);
    return taken;
}

static void checkAllFree(VlThreadPool& pool) {
    for (unsigned i = 0; i < s_nWorkers; ++i) {
        CHECK(s_owner[i] == 0);
        CHECK(s_running[i] == 0);
    }
    Batch all = take(pool, s_nWorkers, 9000);
    Batch sorted = all;
    std::sort(sorted.begin(), sorted.end());
    for (unsigned i = 0; i < s_nWorkers; ++i) CHECK(sorted[i] == i);
    give(pool, all, 9000);
}

static void testPool(VerilatedContext& context, unsigned nWorkers) {
    s_nWorkers = nWorkers;
    s_ran = 0;
    s_nested = 0;
    unsigned expected = 0;
    VlThreadPool pool{&context, nWorkers};
    CHECK(pool.numThreads() == static_cast<int>(nWorkers));

    // Uncontended borrower: returning a batch restores the free workers' order, so the same
    // full-width wave gets the same worker on each lane every time
    const Batch first = wave(pool, nWorkers, 1, false);
    expected += nWorkers;
    for (unsigned i = 0; i < 200; ++i) {
        CHECK(wave(pool, nWorkers, 2 + i, false) == first);
        expected += nWorkers;
    }

    // Empty, singleton, full and partial batches, returned out of the order taken
    for (unsigned n = 0; n <= nWorkers; ++n) {
        Batch x = take(pool, n, 300);
        Batch y = take(pool, nWorkers - n, 301);
        give(pool, x, 300);
        Batch z = take(pool, n, 302);
        give(pool, y, 301);
        give(pool, z, 302);
    }
    checkAllFree(pool);

    // Waves nested inside a task of another wave; properly nested take and return leave the
    // free workers as they were
    const Batch snapshot = wave(pool, nWorkers, 400, false);
    expected += nWorkers;
    if (nWorkers >= 3) {
        const unsigned outer = std::min(nWorkers - 2, 5U);
        for (unsigned j = 0; j < 200; ++j) {
            wave(pool, outer, 500 + j, true);
            expected += outer + 2;
            CHECK(wave(pool, nWorkers, 800 + j, false) == snapshot);
            expected += nWorkers;
        }
        CHECK(s_nested == 200);
    }

    // Concurrent borrowers sharing the pool within its capacity, one also nesting. No order is
    // expected, only exclusive leases and every task run once
    const unsigned nClients = std::max(1U, std::min(3U, nWorkers / 2));
    const bool nestConcurrent = nWorkers >= 5;  // Room for a nested pair besides the clients
    const unsigned width = std::min(3U, (nWorkers - (nestConcurrent ? 2 : 0)) / nClients);
    std::atomic<unsigned> ready{0};
    std::vector<std::thread> clients;
    for (unsigned k = 0; k < nClients; ++k) {
        clients.emplace_back([&, k]() {
            ++ready;
            while (ready != nClients) std::this_thread::yield();
            for (unsigned i = 0; i < 1200; ++i) {
                const unsigned n = width > 1 ? width - ((i + k) % 2) : 1;
                wave(pool, n, 10000 + k * 2000 + i, nestConcurrent && k == 0 && i % 3 == 0);
            }
        });
    }
    for (std::thread& client : clients) client.join();
    for (unsigned k = 0; k < nClients; ++k) {
        for (unsigned i = 0; i < 1200; ++i) {
            expected += width > 1 ? width - ((i + k) % 2) : 1;
            if (nestConcurrent && k == 0 && i % 3 == 0) expected += 2;
        }
    }
    checkAllFree(pool);
    CHECK(s_ran == expected);
    std::printf("workers=%u tasks=%u nested=%u clients=%u\n", nWorkers, s_ran.load(),
                s_nested.load(), nClients);
}

int main(int argc, char** argv) {
    // Only the pools constructed below are used, so the context never creates its own
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->useNumaAssign(false);
    std::vector<unsigned> sizes{1, 2, 3, 5, 8};
    // +workers+<n> tests one pool size, for running the test repeatedly by hand
    if (const char* const argp = contextp->commandArgsPlusMatch("workers+")) {
        if (std::strlen(argp) > std::strlen("+workers+")) {
            sizes = {static_cast<unsigned>(std::atoi(argp + std::strlen("+workers+")))};
        }
    }
    for (const unsigned n : sizes) {
        CHECK(n >= 1 && n <= MAX_WORKERS);
        testPool(*contextp, n);
    }
    std::printf("*-* All Finished *-*\n");
    return 0;
}
