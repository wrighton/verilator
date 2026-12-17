// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include "verilated.h"

#include "svdpi.h"

#include <cstdio>
#include <memory>

#include VM_PREFIX_INCLUDE

extern "C" int get_marker();

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "TOP"}};
    while (!contextp->gotFinish()) {
        topp->eval();
        if (!topp->eventsPending()) break;
        contextp->time(topp->nextTimeSlot());
    }
    // Check, through a DPI export after the run, what the code after the #0 wrote
    svSetScope(svGetScopeFromName("TOP.t"));
    const int marker = get_marker();
    if (marker != 3) {
        printf("%%Error: got=%d exp=3\n", marker);
    } else {
        printf("*-* All Finished *-*\n");
    }
    topp->final();
    return 0;
}
