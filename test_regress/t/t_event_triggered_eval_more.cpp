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
    topp->poke = 0;
    topp->val = 0;
    topp->eval();

    int errors = 0;
    while (contextp->time() < 1000 && !contextp->gotFinish()) {
        contextp->timeInc(5);
        topp->clk = 1;
        topp->eval();
        // A second evaluation in the same time step: the zero-skew drive lands in this step
        topp->val = static_cast<uint8_t>(contextp->time() & 0xff);
        topp->poke = 1;
        topp->eval();
        if (contextp->gotFinish()) break;
        if (!topp->combSeen) {
            VL_PRINTF("%%Error: combSeen low at time %" PRIu64 "\n", contextp->time());
            ++errors;
        }
        if (topp->q != topp->val) {
            VL_PRINTF("%%Error: q=%d, expected %d at time %" PRIu64 "\n", topp->q, topp->val,
                      contextp->time());
            ++errors;
        }
        contextp->timeInc(5);
        topp->clk = 0;
        topp->poke = 0;
        topp->eval();
    }
    if (errors) vl_fatal(__FILE__, __LINE__, "main", "%Error: host checks failed");
    if (!contextp->gotFinish()) {
        vl_fatal(__FILE__, __LINE__, "main", "%Error: Timeout; never got a $finish");
    }
    topp->final();
    return 0;
}
