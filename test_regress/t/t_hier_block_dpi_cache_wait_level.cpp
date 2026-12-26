// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include <verilated.h>

#include VM_PREFIX_INCLUDE

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    VM_PREFIX top{&context};
    top.clk = 0;
    top.go = 1;
    top.n1 = top.n2 = 0;
    top.x = 0;
    top.eval();
    int errors = 0;
    for (int i = 1; i <= 10; ++i) {
        context.timeInc(1);
        top.x = i;
        top.clk = 1;
        top.eval();
        context.timeInc(1);
        top.clk = 0;
        top.n1 = !top.n1;
        top.n2 = !top.n2;
        top.eval();
        if (top.y_level != i) {
            VL_PRINTF("%%Error: %d: y_level got %d\n", i, top.y_level);
            ++errors;
        }
        if (top.y_ready != i) {
            VL_PRINTF("%%Error: %d: y_ready got %d\n", i, top.y_ready);
            ++errors;
        }
    }
    top.final();
    if (!errors) VL_PRINTF("*-* All Finished *-*\n");
    return errors ? 1 : 0;
}
