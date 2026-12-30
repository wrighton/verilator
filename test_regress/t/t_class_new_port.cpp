// DESCRIPTION: Verilator: Verilog Test driver
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include "TestCheck.h"

#include VM_PREFIX_INCLUDE

int errors = 0;

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    VM_PREFIX top{&context};
    for (int i = 0; i < 256; ++i) {
        top.wide = i;
        top.eval();
        TEST_CHECK_EQ(static_cast<int>(top.held), i & 0xf);
        TEST_CHECK_EQ(static_cast<int>(top.same), 1);
    }
    top.final();
    if (!errors) VL_PRINTF("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
