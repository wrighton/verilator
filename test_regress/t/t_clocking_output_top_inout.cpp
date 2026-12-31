// DESCRIPTION: Verilator: Drives of parts of a top inout that C++ writes without an enable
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
    top.clk = 0;
    top.both = 0x50;
    top.eval();
    top.clk = 1;
    top.both = 0xa0;  // The value from outside, set for each eval()
    top.eval();
    // The clocking block must not drive the first value from outside, 5, on the other bits
    TEST_CHECK_EQ(static_cast<int>(top.both & 0x5f), 0x03);
    top.clk = 0;
    top.both = 0xa0;
    top.eval();
    TEST_CHECK_EQ(static_cast<int>(top.both), 0xa0);
    top.final();
    if (!errors) std::printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
