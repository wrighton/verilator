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
#include "svdpi.h"

#include <cstdio>
#include <memory>

static bool throwStop = false;
static bool throwImport = false;

// VL_USER_STOP
void vl_stop(const char*, int, const char*) {
    if (throwStop) throw 1;
}
extern "C" void dpii_report() {
    if (throwImport) throw 1;
}

static int errors = 0;
#define CHECK(got, exp) \
    do { \
        if ((got) != (exp)) { \
            printf("%%Error: line %d: got 0x%x exp 0x%x\n", __LINE__, (int)(got), (int)(exp)); \
            ++errors; \
        } \
    } while (0)

static bool evalThrows(VM_PREFIX* topp) {
    ++topp->other;  // The combinational updates are called, with the same inputs
    try {
        topp->eval();
    } catch (int) { return true; }
    return false;
}

static void put(const char* namep, int value) {
    const vpiHandle hp = vpi_handle_by_name(const_cast<char*>(namep), nullptr);
    CHECK(!hp, false);
    if (!hp) return;
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(hp, &v, nullptr, vpiNoDelay);
    vpi_release_handle(hp);
}

static void check(VM_PREFIX* topp, const char* namep, const CData& out, bool& doThrow,
                  bool onClock) {
    put(namep, 0x20);
    CHECK(evalThrows(topp), false);
    CHECK(out, 0x21);
    doThrow = true;
    if (onClock) {
        topp->clk = 1;
        CHECK(evalThrows(topp), true);
        CHECK(out, 0x21);
    }
    // The evaluation after a write throws, so the next update evaluates too. Neither has results,
    // so the output keeps its value.
    put(namep, 0x40);
    CHECK(evalThrows(topp), true);
    CHECK(out, 0x21);
    CHECK(evalThrows(topp), true);
    CHECK(out, 0x21);
    doThrow = false;
    CHECK(evalThrows(topp), false);
    CHECK(out, 0x41);
    put(namep, 0);
    CHECK(evalThrows(topp), false);
    CHECK(out, 0x01);
}

int main(int argc, char** argv) {
    const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
    contextp->commandArgs(argc, argv);
    const std::unique_ptr<VM_PREFIX> topp{new VM_PREFIX{contextp.get(), "top"}};
    topp->clk = 0;
    topp->in = 1;
    topp->other = 0;
    topp->eval();
    check(topp.get(), "top.t.u.cfg", topp->out, throwStop, true);
    check(topp.get(), "top.t.u_import.cfg", topp->out_import, throwImport, false);
    topp->final();
    if (errors) return 10;
    printf("*-* All Finished *-*\n");
    return 0;
}
