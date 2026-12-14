//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//

#include <verilated.h>
#include <verilated_save.h>

#include <memory>

#include VM_PREFIX_INCLUDE
#include VM_PREFIX_INCLUDE_DPI

// These require the above. Comment prevents clang-format moving them
#include "TestCheck.h"

int errors = 0;

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->threads(TEST_USE_THREADS);
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    const char* const filenamep = VL_STRINGIFY(TEST_OBJ_DIR) "/saved.vltsv";
    const auto cycles = [&](int n) {
        for (int i = 0; i < n; ++i) {
            topp->clk = 1;
            topp->eval();
            topp->clk = 0;
            topp->eval();
        }
    };
    svSetScope(svGetScopeFromName("TOP.t"));
    // Saved after the first change of the class's static member
    cycles(3);
    TEST_CHECK_EQ(get_count(), 42);
    {
        VerilatedSave os;
        os.open(filenamep);
        os << *topp;
    }
    // Changed again, then restored in the same model
    cycles(75);
    TEST_CHECK_EQ(get_count(), 142);
    {
        VerilatedRestore is;
        is.open(filenamep);
        is >> *topp;
    }
    TEST_CHECK_EQ(get_count(), 42);
    topp->final();
    if (!errors) VL_PRINTF("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
