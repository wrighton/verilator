// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <memory>
#include VM_PREFIX_INCLUDE

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};

    topp->clk = 0;
    // In units of 1 ns, the precision: raise the clock at time 10, when updates are due, and stop
    // before the updates due at 111
    while (!contextp->gotFinish()) {
        topp->eval();
        if (!topp->eventsPending()) break;
        const uint64_t next = topp->nextTimeSlot();
        if (next > 50) break;
        contextp->time(next);
        if (next == 10) topp->clk = 1;
    }
    topp->final();
    return 0;
}
