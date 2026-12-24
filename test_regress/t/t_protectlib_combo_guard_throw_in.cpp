// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************

#include "verilated.h"
#include VM_PREFIX_INCLUDE
#include <cstdio>
#include <memory>

static int throws = 0;

// VL_USER_STOP; throws out of the evaluation
void vl_stop(const char*, int, const char*) {
    if (throws < 3) throw 1;
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    int errors = 0;
    topp->clk = 0;
    topp->in = 1;
    topp->other = 0;
    topp->eval();
    topp->clk = 1;
    for (int i = 1; i < 6; ++i) {
        topp->in = i < 3 ? i + 1 : 3;
        topp->other = i;
        bool thrown = false;
        try {
            topp->eval();
        } catch (int) {
            ++throws;
            thrown = true;
        }
        // From the second one on, an evaluation that throws does so before it gives outputs
        const int exp = i <= 3 ? 2 : 3;
        if (thrown == (i <= 3) && topp->out == exp) continue;
        printf("%%Error: evaluation %d: thrown %d, out 0x%x exp 0x%x\n", i, thrown, topp->out,
               exp);
        ++errors;
    }
    topp->final();
    if (errors) return 10;
    printf("*-* All Finished *-*\n");
    return 0;
}
