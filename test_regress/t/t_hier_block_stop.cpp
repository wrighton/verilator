// -*- mode: C++; c-file-style: "cc-mode" -*-
// DESCRIPTION: Verilator: End of the simulation in hierarchical blocks with threads
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <mutex>
#include <thread>

#include VM_PREFIX_INCLUDE

static std::recursive_mutex s_mutex;  // Held by the main thread during each eval
static std::thread::id s_mainThread;

static void onExit(void*) {
    if (std::this_thread::get_id() != s_mainThread) {
        std::printf("%%Error: Exit callback not on the main thread\n");
        std::fflush(stdout);
        std::_Exit(10);
    }
    const std::lock_guard<std::recursive_mutex> lock{s_mutex};
    std::printf("Exit callback\n");
}

int main(int argc, char** argv) {
    s_mainThread = std::this_thread::get_id();
    // End a run that hangs
    std::thread{[]() {
        std::this_thread::sleep_for(std::chrono::seconds{60});
        std::printf("%%Error: Hang\n");
        std::fflush(stdout);
        std::_Exit(11);
    }}.detach();

    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    Verilated::addExitCb(onExit, nullptr);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    topp->clk = 0;
    while (contextp->time() < 100 && !contextp->gotFinish()) {
        const std::lock_guard<std::recursive_mutex> lock{s_mutex};
        topp->eval();
        contextp->timeInc(1);
        topp->clk = !topp->clk;
    }
    topp->final();
    return 0;
}
