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

#include <cstdint>
#include <cstdio>

// A library guarding its combinational update with a parity fold still follows writes
// through the VPI of its state, and changes of its inputs, between evaluations

static VM_PREFIX* topp = nullptr;
static vpiHandle cfgp = nullptr;
static int errors = 0;

#define CHECK(got, exp) \
    do { \
        if ((got) != (exp)) { \
            printf("%%Error: line %d: got %x exp %x\n", __LINE__, (unsigned)(got), \
                   (unsigned)(exp)); \
            ++errors; \
        } \
    } while (0)

static unsigned readCfg() {
    s_vpi_value v;
    v.format = vpiIntVal;
    vpi_get_value(cfgp, &v);
    return v.value.integer & 0xff;
}

static void writeCfg(unsigned value, int flags) {
    s_vpi_value v;
    v.format = vpiIntVal;
    v.value.integer = value;
    vpi_put_value(cfgp, &v, nullptr, flags);
}

static void check(unsigned cfg) {
    for (int rep = 0; rep < 2; ++rep) {
        topp->eval();
        unsigned par = 3;
        for (unsigned i = 0; i < 84; ++i) par ^= ((topp->din[i / 32] >> (i % 32)) & 1U) << (i % 2);
        const uint32_t a = topp->din[0], b = topp->din[1], c = topp->din[2];
        CHECK(topp->dout[0], (a << 2) | par);
        CHECK(topp->dout[1], (b << 2) | (a >> 30));
        CHECK(topp->dout[2], (c << 2) | (b >> 30));
        CHECK(readCfg(), cfg);
        CHECK(topp->status, cfg ^ ((a >> 8) & 0xff));
    }
}

int main(int argc, char** argv) {
    VerilatedContext* const contextp = new VerilatedContext;
    contextp->commandArgs(argc, argv);
    topp = new VM_PREFIX{contextp};
    topp->clk = 0;
    topp->load = 0;
    topp->din[0] = topp->din[1] = topp->din[2] = 0;
    topp->eval();
    cfgp = vpi_handle_by_name(const_cast<PLI_BYTE8*>("TOP.t.u.cfg"), nullptr);
    if (!cfgp) {
        printf("%%Error: cannot find TOP.t.u.cfg\n");
        return 1;
    }
    unsigned cfg = 0x11;
    check(cfg);
    writeCfg(cfg = 0x55, vpiNoDelay);
    check(cfg);
    writeCfg(cfg, vpiNoDelay);
    check(cfg);
    writeCfg(cfg = 0xa7, vpiInertialDelay);
    VerilatedVpi::doInertialPuts();
    check(cfg);
    uint32_t seed = 7001;
    for (int i = 0; i < 64; ++i) {
        for (int w = 0; w < 3; ++w) {
            seed = seed * 1664525U + 1013904223U;
            topp->din[w] = seed;
        }
        topp->din[2] &= 0xfffff;
        topp->load = (i % 3) == 1;
        contextp->timeInc(1);
        check(cfg);
        if ((i % 4) == 0) {
            writeCfg(cfg = (17 * i + 3) & 0x7f, vpiNoDelay);
            check(cfg);
        }
        topp->clk = 1;
        contextp->timeInc(1);
        if (topp->load) cfg = topp->din[0] & 0xff;
        check(cfg);
        topp->clk = 0;
        contextp->timeInc(1);
        check(cfg);
    }
    topp->final();
    delete topp;
    delete contextp;
    if (errors) return 1;
    printf("*-* All Finished *-*\n");
    return 0;
}
