// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include <cstdio>
#include <memory>

#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE

extern "C" void set_assert_on(int on) { Verilated::threadContextp()->assertOn(on != 0); }

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->fatalOnError(false);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    const auto evals = [&](const char* what, int n) {
        for (int i = 0; i < n; ++i) {
            std::printf("-- %s %d\n", what, i);
            topp->eval();
        }
    };
    evals("failing", 2);
    topp->rootp->t__DOT__off = 1;
    evals("assertions turned off by C++ code called by input combinational logic", 2);
    topp->rootp->t__DOT__off = 0;
    evals("assertions turned on by C++ code called by input combinational logic", 2);
    topp->rootp->t__DOT__x = 4;
    evals("passing", 2);
    topp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
