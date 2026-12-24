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
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE

#include "svdpi.h"

#include <cstdio>
#include <memory>

// A register that a DPI import of a hierarchical block writes through the VPI while the block
// is evaluated is seen in the same time step, also if the inputs did not change

static vpiHandle sth = nullptr;

extern "C" void dpii_write(int value) {
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(sth, &v, nullptr, vpiNoDelay);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    sth = vpi_handle_by_name(const_cast<char*>("top.t.u.st"), nullptr);
    int errors = 0;
    topp->clk = 0;
    topp->in = 0xa5;
    topp->eval();
    for (int cyc = 0; cyc < 10; ++cyc) {
        topp->clk = 1;
        topp->eval();
        const int exp = (3 * cyc) ^ 0xa5 ^ (cyc >= 8 ? 8 : 0);
        if (topp->o != exp) {
            printf("%%Error: cyc %d: got 0x%x exp 0x%x\n", cyc, topp->o, exp);
            ++errors;
        }
        topp->clk = 0;
        topp->eval();
    }
    vpi_release_handle(sth);
    topp->final();
    if (errors) return 10;
    printf("*-* All Finished *-*\n");
    return 0;
}
