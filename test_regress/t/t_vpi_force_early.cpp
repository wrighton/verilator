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

#include "TestVpi.h"
#include "vpi_user.h"

#include <cstdio>
#include <cstdlib>
#include <string>

namespace {

// Signals the VPI forces, see the design
const struct {
    const char* namep;
    const char* hexp;  // Value forced, NULL if real
    double expected;  // Value read at time 12
} forced[] = {{"net", "2a", 0x2a},      {"net_part[3:1]", "5", 5}, {"sub_i.in", "2a", 0x2a},
              {"var_none", "2a", 0x2a}, {"var_decl", "2a", 0x2a},  {"var_init", "2a", 0x2a},
              {"var_seq", "2a", 0x2a},  {"var_wide", "2a", 0x2a},  {"var_real", NULL, 1.5},
              {"arr[2]", "2a", 0x2a},   {"arr[1][3:1]", "5", 5},   {"code_force", "2a", 0x0f},
              {"code_rel", "2a", 0x2a}};

vpiHandle handle(const char* namep) {
    const std::string fullname = std::string("t.") + namep;
    const vpiHandle objp = vpi_handle_by_name(const_cast<PLI_BYTE8*>(fullname.c_str()), NULL);
    if (!objp) {
        printf("%%Error: cannot find %s\n", fullname.c_str());
        std::exit(1);
    }
    return objp;
}

void force(const char* namep, const char* hexp) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    if (hexp) {
        value.format = vpiHexStrVal;
        value.value.str = const_cast<PLI_BYTE8*>(hexp);
    } else {
        value.format = vpiRealVal;
        value.value.real = 1.5;
    }
    vpi_put_value(objp, &value, NULL, vpiForceFlag);
}

void release(const char* namep, bool isReal) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = isReal ? vpiRealVal : vpiIntVal;
    vpi_put_value(objp, &value, NULL, vpiReleaseFlag);
}

PLI_INT32 releaseAll(p_cb_data) {
    for (const auto& sig : forced) {
        const TestVpiHandle objp = handle(sig.namep);
        s_vpi_value value;
        value.format = sig.hexp ? vpiIntVal : vpiRealVal;
        vpi_get_value(objp, &value);
        const double got = sig.hexp ? value.value.integer : value.value.real;
        if (got != sig.expected) {
            printf("%%Error: %s: got=%f exp=%f\n", sig.namep, got, sig.expected);
            std::exit(1);
        }
        release(sig.namep, !sig.hexp);
    }
    return 0;
}

PLI_INT32 startOfSimulation(p_cb_data) {
    for (const auto& sig : forced) force(sig.namep, sig.hexp);
    for (const char* const namep : {"net_rel", "var_rel"}) {
        force(namep, "2a");
        release(namep, false);
    }

    s_vpi_time time;
    time.type = vpiSimTime;
    time.high = 0;
    time.low = 12;
    s_cb_data cb;
    cb.reason = cbAfterDelay;
    cb.cb_rtn = releaseAll;
    cb.obj = NULL;
    cb.time = &time;
    cb.value = NULL;
    cb.index = 0;
    cb.user_data = NULL;
    const TestVpiHandle cbp = vpi_register_cb(&cb);
    return 0;
}

void registerCallbacks() {
    s_cb_data cb;
    cb.reason = cbStartOfSimulation;
    cb.cb_rtn = startOfSimulation;
    cb.obj = NULL;
    cb.time = NULL;
    cb.value = NULL;
    cb.index = 0;
    cb.user_data = NULL;
    const TestVpiHandle cbp = vpi_register_cb(&cb);
}

}  // namespace

void (*vlog_startup_routines[])() = {registerCallbacks, 0};
