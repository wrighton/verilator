// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE
#include VM_PREFIX_ROOT_INCLUDE
// The symbol table, through which the test reads how often a block reused its results
#define T_STR2(x) #x
#define T_STR(x) T_STR2(x)
#define T_CAT2(a, b) a##b
#define T_CAT(a, b) T_CAT2(a, b)
#include T_STR(T_CAT(VM_PREFIX, __Syms).h)

#include <cstdio>
#include <cstdlib>
#include <memory>

static VM_PREFIX* s_topp = nullptr;
static int s_step = 0;

static void put(const char* namep, int value) {
    const vpiHandle objp = vpi_handle_by_name(const_cast<PLI_BYTE8*>(namep), nullptr);
    if (!objp) {
        std::printf("%%Error: cannot find %s\n", namep);
        std::exit(1);
    }
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(objp, &v, nullptr, vpiNoDelay);
    vpi_release_handle(objp);
}

// Evaluate and print the outputs
static void step(const char* whatp) {
    s_topp->eval();
    std::printf("[%d] %-20s o1=%d o2=%d o3=%d o4=%d\n", s_step++, whatp, s_topp->o1, s_topp->o2,
                s_topp->o3, s_topp->o4);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    s_topp = topp.get();

    topp->clk = 0;
    topp->a = 1;
    step("start");
    step("quiet");

    // Test: a variable only the VPI writes, read only by logic computing a value
    put("top.t.u_a.pb", 10);
    step("put u_a.pb");
    step("quiet");

    // Test: a variable only the VPI writes, feeding logic writing a public variable
    put("top.t.u_a.pa", 20);
    step("put u_a.pa");
    step("quiet");

    // Test: a variable only the VPI writes, read by logic keeping state
    put("top.t.u_b.pq", 3);
    step("put u_b.pq");
    step("quiet");

    // Test: an input change and a clock edge
    topp->a = 5;
    step("input changed");
    step("quiet");
    topp->clk = 1;
    step("posedge");
    topp->clk = 0;
    step("negedge");

    // Test: writes again, each with the same inputs as the evaluation before
    put("top.t.u_a.pb", 11);
    step("put u_a.pb again");
    put("top.t.u_b.pq", 0);
    step("put u_b.pq 0");
    step("quiet");

#ifdef TEST_REUSE
    // The evaluations with the same inputs and no write reused the results of u_b
    const uint64_t skipped = topp->rootp->vlSymsp->vlInst.TOP__t__DOT__u_b.__Vnontrivs
                                 .__Vdpicache_lib_b_protectlib_combo_update.skippedCount();
    if (skipped == 0) {
        std::printf("%%Error: no combinational update of u_b reused its results\n");
        return 1;
    }
#else
    // The evaluations with the same inputs and no write reused the results of u_a
    const uint64_t skipped = topp->rootp->vlSymsp->vlInst.TOP__t__DOT__u_a.__Vnontrivs
                                 .__Vdpicache_lib_a_protectlib_combo_update.skippedCount();
    if (skipped == 0) {
        std::printf("%%Error: no combinational update of u_a reused its results\n");
        return 1;
    }
#endif

    topp->final();
    std::printf("*-* All Finished *-*\n");
    return 0;
}
