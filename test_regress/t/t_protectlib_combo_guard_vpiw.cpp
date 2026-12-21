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
#include "verilated_vpi.h"

#include VM_PREFIX_INCLUDE

#include <cstdio>

// Each output of a hierarchical block follows a register that the VPI writes between
// evaluations, however often the block is evaluated with unchanged inputs

static VM_PREFIX* topp = nullptr;
static int errors = 0;

#define CHECK(got, exp) \
    do { \
        if ((got) != (exp)) { \
            printf("%%Error: line %d: got 0x%x exp 0x%x\n", __LINE__, (int)(got), (int)(exp)); \
            ++errors; \
        } \
    } while (0)

static vpiHandle handle(const char* namep) {
    const vpiHandle hp = vpi_handle_by_name(const_cast<PLI_BYTE8*>(namep), nullptr);
    if (!hp) {
        printf("%%Error: cannot find %s\n", namep);
        ++errors;
    }
    return hp;
}

static int get(vpiHandle hp) {
    s_vpi_value v;
    v.format = vpiIntVal;
    vpi_get_value(hp, &v);
    return v.value.integer;
}

static void put(vpiHandle hp, int value, int flags = vpiNoDelay) {
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(hp, &v, nullptr, flags);
}

static void eval() {
    topp->eval();
    // Again, with the same inputs
    topp->eval();
}

int main(int argc, char** argv) {
    VerilatedContext* const contextp = new VerilatedContext;
    contextp->commandArgs(argc, argv);
    topp = new VM_PREFIX{contextp};
    topp->clk = 0;
    topp->load = 0;
    topp->din = 3;
    eval();

    const vpiHandle vpiwp = handle("TOP.t.u_vpiw.cfg");
    const vpiHandle forcep = handle("TOP.t.u_force.cfg");
    const vpiHandle cppp = handle("TOP.t.u_cpp.cfg");
    const vpiHandle taskp = handle("TOP.t.u_task.cfg");
    const vpiHandle sensep = handle("TOP.t.u_sense.cfg");
    const auto releaseAll = [&]() {
        for (const vpiHandle hp : {vpiwp, forcep, cppp, taskp, sensep}) {
            if (hp) vpi_release_handle(hp);
        }
    };
    if (errors) {
        releaseAll();
        return 1;
    }

    const auto checkAll = [&]() {
        CHECK(topp->vpiw_out, get(vpiwp) ^ topp->din);
        CHECK(topp->force_out, get(forcep) ^ topp->din);
        CHECK(topp->cpp_out, get(cppp) ^ topp->din);
        CHECK(topp->task_out, get(taskp) ^ topp->din);
        CHECK(topp->write_out, topp->din ^ 0x5a);
    };
    checkAll();
    CHECK(topp->vpiw_out, 0x11 ^ 3);

    // A write between evaluations, read by the next one
    put(vpiwp, 0x55);
    eval();
    checkAll();
    CHECK(topp->vpiw_out, 0x55 ^ 3);

    // No write: nothing changes
    eval();
    CHECK(topp->vpiw_out, 0x55 ^ 3);

    // Several writes before one evaluation
    put(vpiwp, 0x21);
    put(vpiwp, 0x33);
    eval();
    CHECK(topp->vpiw_out, 0x33 ^ 3);

    // A write with an inertial delay applies when the application asks for it
    put(vpiwp, 0x66, vpiInertialDelay);
    eval();
    CHECK(topp->vpiw_out, 0x33 ^ 3);
    VerilatedVpi::doInertialPuts();
    eval();
    CHECK(topp->vpiw_out, 0x66 ^ 3);

    // Force, a write under the force, and release
    put(forcep, 0x77, vpiForceFlag);
    eval();
    checkAll();
    CHECK(topp->force_out, 0x77 ^ 3);
    put(forcep, 0x12);
    eval();
    checkAll();
    CHECK(topp->force_out, 0x77 ^ 3);
    put(forcep, 0, vpiReleaseFlag);
    eval();
    checkAll();
    put(forcep, 0x45);
    eval();
    checkAll();
    CHECK(topp->force_out, 0x45 ^ 3);

    // Registers also public to C++, or written by a public task, follow writes too
    put(cppp, 0x2a);
    put(taskp, 0x3b);
    eval();
    checkAll();
    CHECK(topp->cpp_out, 0x2a ^ 3);
    CHECK(topp->task_out, 0x3b ^ 3);

    // A write that makes a sensitivity fire
    CHECK(topp->sense_out, 3);
    put(sensep, 0x10);
    eval();
    put(sensep, 0x11);
    eval();
    CHECK(topp->sense_out, 1 ^ 3);

    // A write, then a clock edge that loads the register with the inputs
    contextp->timeInc(1);
    put(vpiwp, 0x31);
    topp->din = 0x44;
    topp->load = 1;
    topp->clk = 1;
    eval();
    checkAll();
    CHECK(topp->vpiw_out, 0);
    topp->load = 0;
    topp->clk = 0;
    eval();
    checkAll();
    contextp->timeInc(1);
    topp->clk = 1;
    eval();
    checkAll();
    CHECK(topp->vpiw_out, 0);

    releaseAll();
    topp->final();
    delete topp;
    delete contextp;
    if (errors) return 1;
    printf("*-* All Finished *-*\n");
    return 0;
}
