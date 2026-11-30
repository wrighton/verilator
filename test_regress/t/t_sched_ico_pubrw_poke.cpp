// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include "svdpi.h"

#include <cstdio>
#include <memory>

#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE

static int s_runs = 0;
extern "C" int count(int value) {
    ++s_runs;
    return value;
}

static VM_PREFIX* s_topp = nullptr;
static void flushPoke(void*) { s_topp->rootp->t__DOT__y = 77; }

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    s_topp = topp.get();
    const auto evals = [&](const char* what, int n) {
        for (int i = 0; i < n; ++i) {
            const int before = s_runs;
            topp->eval();
            std::printf("%s %d: y=%d z=%d obs=%d%s\n", what, i, topp->rootp->t__DOT__y,
                        topp->rootp->t__DOT__z, topp->obs,
#ifdef TEST_COUNT_RUNS
                        s_runs != before ? " (reader ran)" : ""
#else
                        ""
#endif
            );
        }
    };
    evals("start", 2);
    topp->rootp->t__DOT__x = 5;
    evals("input changed", 3);
    topp->rootp->t__DOT__y = 100;
    evals("y written by C++", 3);
    topp->rootp->t__DOT__z = 200;
    evals("z written by C++", 3);
    Verilated::addFlushCb(flushPoke, nullptr);
    Verilated::runFlushCallbacks();
    Verilated::removeFlushCb(flushPoke, nullptr);
    evals("output written by a flush callback", 2);
    topp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
