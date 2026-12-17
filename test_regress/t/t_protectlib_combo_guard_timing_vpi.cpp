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

#include <cstdio>
#include <cstdlib>

// A hierarchical block with a suspended process guards its combinational update against
// unchanged inputs, and still follows a write through the VPI of the state of the block

static VM_PREFIX* topp = nullptr;
static int errors = 0;

#define CHECK(got, exp) \
    do { \
        if ((got) != (exp)) { \
            printf("%%Error: line %d: got %d exp %d\n", __LINE__, (int)(got), (int)(exp)); \
            ++errors; \
        } \
    } while (0)

static void eval() {
    topp->eval();
    // Again, with the same inputs
    topp->eval();
}

static void cycle() {
    topp->clk = 1;
    eval();
    topp->clk = 0;
    eval();
}

int main(int argc, char** argv) {
    VerilatedContext* const contextp = new VerilatedContext;
    contextp->commandArgs(argc, argv);
    topp = new VM_PREFIX{contextp};
    topp->clk = 0;
    topp->in = 3;
    eval();
    CHECK(topp->o, 3 ^ 0x5a);
    CHECK(topp->w, 0);

    cycle();
    CHECK(topp->w, 0x10);

    // A write of the block's state with the same inputs, read when the process resumes
    const vpiHandle stp = vpi_handle_by_name(const_cast<PLI_BYTE8*>("TOP.t.u.st"), nullptr);
    if (!stp) {
        printf("%%Error: cannot find TOP.t.u.st\n");
        return 1;
    }
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = 0x21;
    vpi_put_value(stp, &v, nullptr, vpiNoDelay);
    vpi_release_handle(stp);
    eval();
    CHECK(topp->o, 3 ^ 0x5a);
    CHECK(topp->w, 0x10);
    cycle();
    CHECK(topp->w, 0x31);

    topp->in = 4;
    eval();
    CHECK(topp->o, 4 ^ 0x5a);
    cycle();
    CHECK(topp->w, 0x52);

    topp->final();
    delete topp;
    delete contextp;
    if (errors) return 1;
    printf("*-* All Finished *-*\n");
    return 0;
}
