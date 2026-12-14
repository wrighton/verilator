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

#include VM_PREFIX_INCLUDE
#include "verilated.h"

#include <cstdio>
#include <cstring>
#include <memory>

// Print the draws of one model, with another model in another context drawing between them
// when the argument is +interleave
int main(int argc, char** argv) {
    const bool interleave = argc > 1 && !std::strcmp(argv[1], "+interleave");
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    const std::unique_ptr<VerilatedContext> otherContextp{new VerilatedContext};
    const std::unique_ptr<VM_PREFIX> otherp{new VM_PREFIX{otherContextp.get(), "other"}};
    for (int cycle = 0; cycle < 16; ++cycle) {
        topp->clk = cycle & 1;
        topp->eval();
        if (interleave) {
            otherp->clk = cycle & 1;
            otherp->eval();
        }
        if (topp->clk) std::printf("draw %d: %08x\n", cycle / 2, topp->x);
    }
    topp->final();
    otherp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
