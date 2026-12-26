// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include VM_PREFIX_INCLUDE

// Changes one input or the clock, or nothing, before each evaluation
int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    VM_PREFIX top{&context};
    uint32_t state = 0x2545f491U;
    top.clk = 0;
    top.x = 1;
    top.s = 0;
    top.eval();
    int bad = 0;
    for (int i = 0; i < 400; ++i) {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        const uint32_t value = state >> 3;
        const int op = value % 10;
        if (op == 0) top.x = value >> 4;
        if (op == 1) top.s = value >> 4;
        if (op == 2 || op == 3) top.clk = !top.clk;
        context.timeInc(1);
        top.eval();
        if (top.bad) {
            VL_PRINTF("%%Error: evaluation %d: outputs differ, 'b%d%d\n", i, top.bad >> 1,
                      top.bad & 1);
            ++bad;
        }
    }
    if (bad) {
        VL_PRINTF("%%Error: %d evaluations differ\n", bad);
        return 1;
    }
    VL_PRINTF("*-* All Finished *-*\n");
    top.final();
    return 0;
}
