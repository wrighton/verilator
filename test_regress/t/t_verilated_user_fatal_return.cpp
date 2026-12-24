// -*- mode: C++; c-file-style: "cc-mode" -*-
// DESCRIPTION: Verilator: A user's vl_fatal that returns after an error at run time
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <verilated.h>

#include <cstdio>
#include <memory>

#include VM_PREFIX_INCLUDE

void vl_fatal(const char*, int, const char*, const char* msg) {
    std::printf("User fatal: %s\n", msg);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    topp->clk = 0;
    while (contextp->time() < 100 && !contextp->gotFinish()) {
        topp->eval();
        contextp->timeInc(1);
        topp->clk = !topp->clk;
    }
    topp->final();
    return 0;
}
