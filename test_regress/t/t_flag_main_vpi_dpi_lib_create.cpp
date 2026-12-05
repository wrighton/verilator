// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

// VPI library loaded at runtime via +verilator+vpi+, calling the DPI export of a library made
// by --protect-lib that the model links

#include "svdpi.h"
#include "vpi_user.h"

extern "C" int px();  // In the library

static PLI_INT32 start_of_sim_cb(p_cb_data /*cb_data*/) {
    svSetScope(svGetScopeFromName("t.p"));
    const int p = px();
    vpi_printf(const_cast<char*>("px=%d\n"), p);
    if (p == 7) vpi_printf(const_cast<char*>("*-* All Finished *-*\n"));
    return 0;
}

static void register_callbacks() {
    t_cb_data cb_data;
    s_vpi_time t;
    t.type = vpiSuppressTime;
    cb_data.reason = cbStartOfSimulation;
    cb_data.cb_rtn = start_of_sim_cb;
    cb_data.obj = nullptr;
    cb_data.time = &t;
    cb_data.value = nullptr;
    cb_data.user_data = nullptr;
    vpi_register_cb(&cb_data);
}

extern "C" {
void (*vlog_startup_routines[])() = {register_callbacks, nullptr};
}
