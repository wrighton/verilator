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

#include <memory>

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->clk = 0;
    topp->a = 0;
    topp->poke = 0;
    topp->eval();
    for (int i = 0; i < 4; ++i) {
        contextp->timeInc(10);
        topp->clk = 1;
        topp->eval();
        topp->clk = 0;
        topp->eval();
        topp->a = 1;
        topp->eval();
        topp->clk = 1;
        topp->eval();
        topp->poke = 1;
        topp->eval();
        contextp->timeInc(10);
        topp->clk = 0;
        topp->a = 0;
        topp->poke = 0;
        topp->eval();
    }
    topp->final();
    VL_PRINTF("*-* All Finished *-*\n");
    return 0;
}
