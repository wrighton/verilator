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
#include VM_PREFIX_ROOT_INCLUDE

#include <memory>

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->d = 0;
    topp->eval();
    for (int i = 1; i <= 9; ++i) {
        topp->d = i;
        // Force the variable for one evaluation
        topp->rootp->t__DOT__f__VforceEn = i == 4 ? 0x7fff : 0;
        topp->rootp->t__DOT__f__VforceVal = 123;
        topp->eval();
    }
    topp->final();
    return 0;
}
