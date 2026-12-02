// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilatedos.h"

#include "verilated.h"

#include <memory>
#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{"top"}};
    auto& en = topp->rootp->t__DOT__s__VforceEn;
    auto& val = topp->rootp->t__DOT__s__VforceVal;
    while (!contextp->gotFinish()) {
        topp->clk = !topp->clk;
        topp->eval();
        if (topp->clk) {
            if (topp->cyc == 1) {
                val.__PVT__a = 0x5;
                val.__PVT__b = 0x67;
                en = 1;
                topp->eval();
            } else if (topp->cyc == 5) {
                en = 0;
                topp->eval();
            }
        }
        contextp->timeInc(5);
    }
    return 0;
}
