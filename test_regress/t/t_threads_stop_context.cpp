// -*- mode: C++; c-file-style: "cc-mode" -*-
// DESCRIPTION: Verilator: End of the simulation in a model that an mtask runs
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <cstdio>
#include <memory>

#include VM_PREFIX_INCLUDE

static void run(VerilatedContext* contextp, VM_PREFIX* topp) {
    topp->clk = 0;
    // The model must end by itself, before the time limit
    while (contextp->time() < 100 && !contextp->gotFinish()) {
        topp->eval();
        contextp->timeInc(1);
        topp->clk = !topp->clk;
    }
}

extern "C" int run_inner() {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    const char* argv[] = {"inner", "+inner"};
    contextp->commandArgs(2, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "inner"}};
    run(contextp.get(), topp.get());
    std::printf("%%Error: Inner model did not end the simulation\n");
    return 1;
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    run(contextp.get(), topp.get());
    return 0;
}
