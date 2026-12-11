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

// The headers of the root and of module 't', named after the model
#define STRINGIFY_(x) #x
#define MODEL_HEADER_(prefix, suffix) STRINGIFY_(prefix##suffix.h)
#define MODEL_HEADER(prefix, suffix) MODEL_HEADER_(prefix, suffix)
#include MODEL_HEADER(VM_PREFIX, ___024root)
#include MODEL_HEADER(VM_PREFIX, _t)

#include <memory>

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    // Write the variable through the section's code on every other evaluation
    for (int i = 0; i < 10; ++i) {
        if (i % 2 == 0) topp->rootp->t->poke(i + 1);
        topp->clk = i & 1;
        topp->eval();
    }
    topp->final();
    return 0;
}
