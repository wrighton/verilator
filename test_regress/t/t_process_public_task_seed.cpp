// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE
#include "Vt_process_public_task_seed_t.h"

static VM_PREFIX* s_topp = nullptr;  // Model whose public task the import calls

// Starts the public task, which suspends; the model resumes it
extern "C" void c_call_f() { (void)s_topp->rootp->t->f(); }

int main() {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    VM_PREFIX top{contextp.get(), "top"};
    s_topp = &top;
    top.eval();
    while (!contextp->gotFinish() && top.eventsPending()) {
        contextp->time(top.nextTimeSlot());
        top.eval();
    }
    top.final();
    return 0;
}
