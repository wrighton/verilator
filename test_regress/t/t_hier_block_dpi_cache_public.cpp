// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include <verilated.h>
#include <verilated_syms.h>

#include VM_PREFIX_INCLUDE

// Write the variable 'q' of an instance directly
static void write(const VerilatedContext& context, const char* scopep, int value) {
    const VerilatedScope* const scp = context.scopeFind(scopep);
    VerilatedVar* const varp = scp ? scp->varFind("q") : nullptr;
    if (!varp) {
        VL_PRINTF("%%Error: no variable q in %s\n", scopep);
        std::exit(1);
    }
    *static_cast<CData*>(varp->datap()) = value;
}

int main(int argc, char** argv) {
    VerilatedContext context;
    context.commandArgs(argc, argv);
    VM_PREFIX top{&context, "top"};
    top.n1 = top.n2 = 0;
    top.eval();
    int errors = 0;
    const auto check = [&](const char* name, int got, int exp) {
        if (got == exp) return;
        VL_PRINTF("%%Error: %s got %d exp %d\n", name, got, exp);
        ++errors;
    };
    for (int i = 1; i <= 10; ++i) {
        write(context, "top.t.u_flat", i);
#ifndef TEST_VPI_ONLY  // Else only the VPI may write it
        write(context, "top.t.u_flat_rw", i + 1);
#endif
        context.timeInc(1);
        top.n1 = !top.n1;
        top.n2 = !top.n2;
        top.eval();
        check("y_flat", top.y_flat, i);
#ifndef TEST_VPI_ONLY
        check("y_flat_rw", top.y_flat_rw, i + 1);
#endif
    }
    top.final();
    if (!errors) VL_PRINTF("*-* All Finished *-*\n");
    return errors ? 1 : 0;
}
