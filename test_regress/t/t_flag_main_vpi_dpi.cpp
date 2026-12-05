// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

// VPI library loaded at runtime via +verilator+vpi+, using all the kinds of symbols such a
// library may resolve from the model executable: VPI functions, svdpi functions, a DPI export
// function of the model, and functions of the user's --exe sources and archives

#include "svdpi.h"
#include "vpi_user.h"

extern "C" int dpix_add(int a);
extern "C" int Vtb_helper();  // t_flag_main_vpi_dpi_user.cpp
int my_Vl_fn(int a);  // t_flag_main_vpi_dpi_user.cpp
extern "C" int user_lib_fn();  // t_flag_main_vpi_dpi_lib.cpp, in an archive

static const int MAX_TICKS = 10;
static vpiHandle s_count_handle = nullptr;

static PLI_INT32 count_change_cb(p_cb_data /*cb_data*/) {
    s_vpi_value val;
    val.format = vpiIntVal;
    vpi_get_value(s_count_handle, &val);
    if (val.value.integer < MAX_TICKS) return 0;
    // The DPI export adds 'count' to its argument
    const svScope scope = svGetScopeFromName("t");
    if (!scope) {
        vpi_printf(const_cast<char*>("ERROR: no scope t\n"));
        vpi_control(vpiFinish, 1);
        return 0;
    }
    svSetScope(scope);
    const int sum = dpix_add(100);
    if (sum != 100 + val.value.integer) {
        vpi_printf(const_cast<char*>("ERROR: dpix_add(100) = %d with count %d\n"), sum,
                   val.value.integer);
        vpi_control(vpiFinish, 1);
        return 0;
    }
    vpi_printf(const_cast<char*>("dpix_add(100) = %d\n"), sum);
    vpi_printf(const_cast<char*>("Vtb_helper() = %d, my_Vl_fn(3) = %d, user_lib_fn() = %d\n"),
               Vtb_helper(), my_Vl_fn(3), user_lib_fn());
    vpi_printf(const_cast<char*>("*-* All Finished *-*\n"));
    vpi_control(vpiFinish, 0);
    return 0;
}

static PLI_INT32 start_of_sim_cb(p_cb_data /*cb_data*/) {
    s_count_handle = vpi_handle_by_name(const_cast<char*>("t.count"), nullptr);
    if (!s_count_handle) {
        vpi_printf(const_cast<char*>("ERROR: cannot find t.count\n"));
        vpi_control(vpiFinish, 1);
        return 0;
    }
    t_cb_data cb_data;
    s_vpi_time t;
    s_vpi_value val;
    t.type = vpiSuppressTime;
    val.format = vpiSuppressVal;
    cb_data.reason = cbValueChange;
    cb_data.cb_rtn = count_change_cb;
    cb_data.obj = s_count_handle;
    cb_data.time = &t;
    cb_data.value = &val;
    cb_data.user_data = nullptr;
    vpi_register_cb(&cb_data);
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
