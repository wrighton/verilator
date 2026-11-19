// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include "verilated.h"

#include "TestCheck.h"
#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE
#include "Vt_timing_outline_own_process_t.h"

int errors = 0;

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->eval();
    // Called from C++, the public task has no process of its caller, so makes its own
    topp->rootp->t->pub(13);
    while (!contextp->gotFinish() && topp->eventsPending()) {
        contextp->time(topp->nextTimeSlot());
        topp->eval();
    }
    // Its parts see its process, so process::self() there is the process it started in
    TEST_CHECK_EQ(topp->rootp->t->d, 8191);
    // Waiting for and disabling the forks of that process
    TEST_CHECK_EQ(topp->rootp->t->e, 3);
    TEST_CHECK_EQ(topp->rootp->t->f, 0);
    topp->final();
    if (errors) return 10;
    printf("*-* All Finished *-*\n");
    return 0;
}
