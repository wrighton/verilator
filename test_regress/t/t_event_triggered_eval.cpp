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
#include "verilated_vcd_c.h"

#include "Vt_event_triggered_eval__Dpi.h"
#include VM_PREFIX_INCLUDE

#include <memory>

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    contextp->traceEverOn(true);

    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    const std::unique_ptr<VerilatedVcdC> tfp{new VerilatedVcdC};
    topp->trace(tfp.get(), 99);
    tfp->open(VL_STRINGIFY(TEST_OBJ_DIR) "/simx.vcd");

    // Dumps have times of their own, which also advance between evaluations in a time step
    uint64_t dumpTime = 0;
    topp->clk = 0;
    topp->poke = 0;
    topp->eval();
    tfp->dump(dumpTime++);

    svSetScope(svGetScopeFromName("TOP.t"));
    while (contextp->time() < 1000) {
        contextp->timeInc(5);
        fireHostEvent();
        topp->clk = 1;
        topp->eval();
        tfp->dump(dumpTime++);
        // A second evaluation in the same time step
        topp->poke = 1;
        topp->eval();
        tfp->dump(dumpTime++);
        contextp->timeInc(5);
        if (contextp->gotFinish()) break;
        topp->clk = 0;
        topp->poke = 0;
        topp->eval();
        tfp->dump(dumpTime++);
    }
    tfp->close();

    if (!contextp->gotFinish()) {
        vl_fatal(__FILE__, __LINE__, "main", "%Error: Timeout; never got a $finish");
    }
    topp->final();
    return 0;
}
