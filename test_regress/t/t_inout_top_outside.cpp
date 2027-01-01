// DESCRIPTION: Verilator: Verilog Test top level C++ file
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include "TestCheck.h"

#include <memory>

#include VM_PREFIX_INCLUDE

int errors = 0;

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{&context}};
    VM_PREFIX& top = *topp;

    top.clk = 0;
    top.en = 0;
    top.bit_en = 0;
    top.some_en = 0;
    top.many_en[0] = top.many_en[1] = top.many_en[2] = 0;
    top.value = 0;
    top.eval();
#ifdef T_PULLED  // A library's wrapper does not have the pull
    TEST_CHECK_EQ(int(top.pulled_o), 0xf);
    top.en = 1;
    top.eval();
    TEST_CHECK_EQ(int(top.pulled_o), 0);
    top.en = 0;
    top.eval();
    TEST_CHECK_EQ(int(top.pulled_o), 0xf);
#endif

    // What is written from outside where the design does not drive
    int outside = 0;
    for (int i = 0; i < 64; ++i) {
        // Let go of, or drive, before the write from outside, which is then of this value
        top.en = (i >> 2) & 1;
        top.bit_en = i % 5 ? 0x0f << (i % 5) : 0;
        top.some_en = 0x5a0f00ff3cULL >> (i % 7);
        for (int w = 0; w < 3; ++w)
            top.many_en[w] = (0x0ff0a5c3U >> (i % 9 + w)) & (w == 2 ? 0x3f : ~0U);
        top.eval();
        outside = (i * 37 + 0xa5) & 0xff;
        if (!top.en) {
            top.whole = outside;
            top.pulled = outside & 0xf;
            top.wide[0] = outside;
            top.wide[1] = i;
            top.wide[2] = i & 0x3f;
        }
        top.each = (top.each & top.bit_en) | (outside & ~top.bit_en);
        const uint64_t someOutside = (outside * 0x0101010101ULL) & 0x7fffffffffULL;
        const uint32_t manyOutside = outside * 0x01010101U;
        top.some = (top.some & top.some_en) | (someOutside & ~top.some_en);
        for (int w = 0; w < 3; ++w) {
            top.many[w] = (top.many[w] & top.many_en[w])
                          | (manyOutside & ~top.many_en[w] & (w == 2 ? 0x3f : ~0U));
        }
        top.eval();
        // Neither another value, as of an enabled or disabled driver, nor a clock changes it
        for (int step = 0; step < 4; ++step) {
            if (step == 1) top.value = i * 11 + 3;
            if (step > 1) top.clk = !top.clk;
            top.eval();
            const int whole = top.en ? top.value : outside;
            const int each = (top.value & top.bit_en) | (outside & ~top.bit_en & 0xff);
            TEST_CHECK_EQ(int(top.whole), whole);
            TEST_CHECK_EQ(int(top.whole_o), whole);
            TEST_CHECK_EQ(int(top.pulled_o), whole & 0xf);
            TEST_CHECK_EQ(int(top.each), each);
            TEST_CHECK_EQ(int(top.each_o), each);
            const uint64_t someValue = (top.value * 0x0101010101ULL) & 0x7fffffffffULL;
            TEST_CHECK_EQ(uint64_t(top.some),
                          (someValue & top.some_en) | (someOutside & ~top.some_en));
            for (int w = 0; w < 3; ++w) {
                const uint32_t many
                    = (top.value * 0x01010101U & top.many_en[w]) | (manyOutside & ~top.many_en[w]);
                TEST_CHECK_EQ(top.many[w], many & (w == 2 ? 0x3f : ~0U));
            }
            TEST_CHECK_EQ(int(top.wide_o[0]), top.en ? (0x15500 | top.value) : outside);
            TEST_CHECK_EQ(int(top.wide_o[1]), top.en ? 0 : i);
            TEST_CHECK_EQ(int(top.wide_o[2]), top.en ? 0 : (i & 0x3f));
            TEST_CHECK_EQ(int(top.echo_o), top.value & 0xf);
        }
        if (errors) break;
    }

    top.final();
    if (!errors) printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
