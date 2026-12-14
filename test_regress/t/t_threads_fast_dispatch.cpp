// DESCRIPTION: Verilator: C++ test main for fast worker dispatch
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"
#include "verilated_threads.h"

#include "Vt_threads_fast_dispatch.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

static uint32_t stepRef(uint32_t r, uint32_t seed) {
    uint32_t x = r ^ seed;
    for (int i = 0; i < 64; ++i) x = (x * 0x01000193u) ^ (x >> 7) ^ static_cast<uint32_t>(i);
    return x;
}

static bool evalLoop(Vt_threads_fast_dispatch* topp, uint32_t baseSeed, int bursts, int cycs,
                     int sleepMs) {
    uint32_t refA = 0;
    uint32_t refB = 0;
    topp->clk = 0;
    topp->seed = baseSeed;
    topp->eval();

    for (int burst = 0; burst < bursts; ++burst) {
        if (burst > 0 && sleepMs > 0) {
            std::this_thread::sleep_for(std::chrono::milliseconds(sleepMs));
        }
        for (int cyc = 0; cyc < cycs; ++cyc) {
            const uint32_t s = baseSeed + static_cast<uint32_t>(burst * cycs + cyc);
            topp->seed = s;
            topp->clk = 1;
            topp->eval();
            refA = stepRef(refA, s);
            refB = stepRef(refB, s ^ 0x5a5aa5a5u);
            if (topp->out_a != refA || topp->out_b != refB) {
                std::fprintf(stderr,
                             "%%Error: mismatch burst=%d cyc=%d got=(%08x,%08x) exp=(%08x,%08x)\n",
                             burst, cyc, topp->out_a, topp->out_b, refA, refB);
                return false;
            }
            topp->clk = 0;
            topp->eval();
        }
    }
    return true;
}

// One producer's task: must run after that producer's previous task
struct FifoTask final {
    std::atomic<int>* nextp;  // Next sequence number expected from this producer
    std::atomic<bool>* badp;  // Set on an out-of-order task
    int seq;  // Position in this producer's submission order
};

static void runFifoTask(VlSelfP selfp) {
    const FifoTask* const taskp = static_cast<const FifoTask*>(selfp);
    if (taskp->nextp->load(std::memory_order_relaxed) != taskp->seq) taskp->badp->store(true);
    taskp->nextp->store(taskp->seq + 1, std::memory_order_relaxed);
}

// Several producers mix addTask and addTaskFast on one worker; each producer's tasks must run
// in submission order and none may be lost
static bool mixedProducers(VerilatedContext* contextp) {
    constexpr int N_PRODUCERS = 2;
    constexpr int N_TASKS = 3000;
    VlThreadPool pool{contextp, 1};
    VlWorkerThread* const workerp = pool.workerp(0);
    std::atomic<int> next[N_PRODUCERS]{};
    std::atomic<bool> bad{false};
    std::vector<std::vector<FifoTask>> tasks(N_PRODUCERS);
    std::vector<std::thread> producers;
    for (int p = 0; p < N_PRODUCERS; ++p) {
        for (int i = 0; i < N_TASKS; ++i) tasks[p].push_back(FifoTask{&next[p], &bad, i});
        producers.emplace_back([&, p] {
            for (int i = 0; i < N_TASKS; ++i) {
                if (i % 2) {
                    workerp->addTaskFast(runFifoTask, &tasks[p][i]);
                } else {
                    workerp->addTask(runFifoTask, &tasks[p][i]);
                }
            }
        });
    }
    for (std::thread& t : producers) t.join();
    workerp->wait();
    for (int p = 0; p < N_PRODUCERS; ++p) {
        if (next[p].load() != N_TASKS) {
            std::fprintf(stderr, "%%Error: producer %d ran %d of %d tasks\n", p, next[p].load(),
                         N_TASKS);
            return false;
        }
    }
    if (bad.load()) std::fprintf(stderr, "%%Error: task ran out of submission order\n");
    return !bad.load();
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->threads(2);

    // Part 1: bursts of evaluations separated by idle gaps give the reference results.
    {
        const std::unique_ptr<Vt_threads_fast_dispatch> topp{
            new Vt_threads_fast_dispatch{contextp.get(), "TOP_single"}};
        if (!evalLoop(topp.get(), 0x12345678u, 6, 50, 15)) return 1;
        topp->final();
    }

    // Part 2: two models on one context, each built and evaluated on its own thread, evaluating
    // concurrently, give the reference results.
    std::mutex ctorMtx;
    std::atomic<int> ready{0};
    std::atomic<bool> ok0{false};
    std::atomic<bool> ok1{false};
    auto worker = [&](const char* namep, uint32_t seed, std::atomic<bool>& ok) {
        std::unique_ptr<Vt_threads_fast_dispatch> topp;
        {
            const std::lock_guard<std::mutex> lk{ctorMtx};
            topp.reset(new Vt_threads_fast_dispatch{contextp.get(), namep});
        }
        ready.fetch_add(1, std::memory_order_acq_rel);
        while (ready.load(std::memory_order_acquire) < 2) std::this_thread::yield();
        ok.store(evalLoop(topp.get(), seed, 1, 2000, 0));
        topp->final();
        const std::lock_guard<std::mutex> lk{ctorMtx};
        topp.reset();
    };
    std::thread t0{worker, "TOP0", 0x10000000u, std::ref(ok0)};
    std::thread t1{worker, "TOP1", 0x20000000u, std::ref(ok1)};
    t0.join();
    t1.join();
    if (!ok0.load() || !ok1.load()) return 1;

    // Part 3: tasks from several producers to one worker run in each producer's order.
    if (!mixedProducers(contextp.get())) return 1;

    std::printf("*-* All Finished *-*\n");
    return 0;
}
