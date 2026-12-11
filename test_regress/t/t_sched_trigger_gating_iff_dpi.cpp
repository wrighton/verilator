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

#include "svdpi.h"

#include VM_PREFIX_INCLUDE

#include <memory>

extern "C" void dpi_write_x();

extern "C" void dpi_callback() {
    static bool s_called = false;
    if (s_called) return;
    s_called = true;
    dpi_write_x();
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    // A write the trigger reading 'x' sees, then a clock edge
    for (const int step : {0, 1, 2, 3, 4}) {
        topp->warm = step == 1;
        topp->clk = step == 3;
        topp->eval();
    }
    topp->final();
    return 0;
}
