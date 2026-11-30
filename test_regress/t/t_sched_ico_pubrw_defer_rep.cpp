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

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->fatalOnError(false);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    for (int cyc = 0; cyc < 8; ++cyc) {
        topp->clk = 1;
        std::printf("-- cycle %d, posedge\n", cyc);
        topp->eval();
        std::printf("-- cycle %d, again\n", cyc);
        topp->eval();
        contextp->timeInc(1);
        topp->clk = 0;
        std::printf("-- cycle %d, negedge\n", cyc);
        topp->eval();
        contextp->timeInc(1);
    }
    topp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
