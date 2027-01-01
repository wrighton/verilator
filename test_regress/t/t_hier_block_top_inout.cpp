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

    top.en = 0;
    top.value = 0x3c;
    top.eval();

    for (int i = 0; i < 16; ++i) {
        // Written from outside, as the design does not drive them now
        const int written = (i * 37 + 0xa5) & 0xff;
        top.rd = written;
        top.io = written ^ 0xff;
        top.eval();
        TEST_CHECK_EQ(int(top.rd), written);
        TEST_CHECK_EQ(int(top.rd_o), written);
        TEST_CHECK_EQ(int(top.rd_block_o), written);
        TEST_CHECK_EQ(int(top.io), written ^ 0xff);
        TEST_CHECK_EQ(int(top.io_o), written ^ 0xff);
        TEST_CHECK_EQ(int(top.io_block_o), written ^ 0xff);
    }

    // Driven by the design
    top.en = 1;
    top.eval();
    TEST_CHECK_EQ(int(top.rd_o), 0x3c);
    TEST_CHECK_EQ(int(top.rd_block_o), 0x3c);
    TEST_CHECK_EQ(int(top.io_o), 0x3c);
    TEST_CHECK_EQ(int(top.io_block_o), 0x3c);

    top.final();
    if (!errors) printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
