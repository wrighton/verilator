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
    contextp->traceEverOn(true);
    const std::unique_ptr<VM_PREFIX> ap{new VM_PREFIX{contextp.get(), "A"}};
    const std::unique_ptr<VM_PREFIX> bp{new VM_PREFIX{contextp.get(), "B"}};
    ap->a = 3;
    bp->a = 5;
    // The first evaluation of A dumps both models, before that of B. A change of B is dumped with
    // the next time, so there is none in the last, else that had two values of it.
    for (int i = 0; i < 6; ++i) {
        const bool clk = i < 5 && (i & 1);
        ap->clk = clk;
        ap->eval();
        bp->clk = clk;
        bp->eval();
        contextp->timeInc(1);
    }
    ap->final();
    bp->final();
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
