// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>
#include VM_PREFIX_INCLUDE

// Kills all assertions after the clock event of n == 2, the fourth, then turns them on
int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    int rises = 0;
    for (int cycle = 0; cycle < 40 && !contextp->gotFinish(); ++cycle) {
        topp->clk = !topp->clk;
        topp->eval();
        contextp->timeInc(5);
        if (topp->clk && ++rises == 4) {
            contextp->assertCtl(5, 0xf, 7);
            contextp->assertCtl(3, 0xf, 7);
        }
    }
    topp->final();
    return contextp->gotFinish() ? 0 : 1;
}
