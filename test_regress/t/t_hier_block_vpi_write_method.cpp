// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE

#include <cstdio>
#include <memory>

static void put(const char* namep, int value, int flags) {
    vpiHandle handlep = vpi_handle_by_name(const_cast<char*>(namep), nullptr);
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(handlep, &v, nullptr, flags);
    vpi_release_handle(handlep);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get()}};
    topp->clk = 0;
    topp->d = 1;
    topp->eval();

    int errors = 0;
    int sum = 0;
    int dep = 0;
    int hold = 0;
    int forced = -1;  // The forced value, or -1 without a force
    for (int cyc = 0; cyc < 30; ++cyc) {
        const int value = (cyc * 37 + 5) & 0x7f;
        contextp->timeInc(1);
        if (cyc % 3 == 0) {
            put("TOP.t.u.dep", value, vpiNoDelay);
            dep = value;
        } else if (cyc % 3 == 1) {
            put("TOP.t.u.net", value, vpiForceFlag);
            forced = value;
        } else {
            put("TOP.t.u.net", 0, vpiReleaseFlag);
            forced = -1;
        }
        topp->clk = 1;
        topp->eval();
        sum = (sum + (topp->d ^ hold)) & 0x7f;
        hold = (topp->d >> 4) == 7;
        const int net = ~(topp->d ^ hold) & 0x7f;
        const int exp = sum ^ dep ^ (forced >= 0 ? forced : net);
        if (topp->o != exp) {
            printf("%%Error: cycle %d: got %x exp %x\n", cyc, topp->o, exp);
            ++errors;
        }

        contextp->timeInc(1);
        topp->clk = 0;
        topp->d = (cyc * 11 + 3) & 0x7f;
        topp->eval();
    }

    topp->final();
    if (!errors) printf("*-* All Finished *-*\n");
    return errors ? 10 : 0;
}
