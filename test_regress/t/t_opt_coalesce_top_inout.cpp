// DESCRIPTION: Verilator: Verilog Test top level C++ file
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
    top.en = 0;
    top.drive = 6;
    top.eval();

    for (int i = 0; i < 16; ++i) {
        // Written from outside, as nothing in the design drives them
        const int value = (i * 5 + 9) & 0xf;
        top.rd = value;
        top.io = value ^ 0xf;
        top.wide[0] = value;
        top.wide[1] = 0;
        top.wide[2] = value;
        top.clk = 0;
        top.eval();
        TEST_CHECK_EQ(int(top.rd_o), value);
        TEST_CHECK_EQ(int(top.part_o), (value >> 1) & 3);
        TEST_CHECK_EQ(int(top.copy_o), value);
        TEST_CHECK_EQ(int(top.sub0_o), value);
        TEST_CHECK_EQ(int(top.sub1_o), value);
        TEST_CHECK_EQ(int(top.pad_o), value);
        TEST_CHECK_EQ(int(top.io_o), value ^ 0xf);
        TEST_CHECK_EQ(top.wide_o[0], value);
        TEST_CHECK_EQ(top.wide_o[2], value);
        top.clk = 1;
        top.eval();
        TEST_CHECK_EQ(int(top.ff_o), value);
    }

    // Driven by the design
    top.en = 1;
    top.eval();
    TEST_CHECK_EQ(int(top.io), 6);
    TEST_CHECK_EQ(int(top.io_o), 6);

    top.final();
    if (!errors) printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
