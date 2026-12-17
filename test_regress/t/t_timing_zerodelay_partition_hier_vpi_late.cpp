// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0
//
//*************************************************************************

#include "svdpi.h"
#include "vpi_user.h"

#include <cstdio>

// Read an integral variable through the VPI
extern "C" int peek(const char* namep) {
    vpiHandle const handle = vpi_handle_by_name(const_cast<PLI_BYTE8*>(namep), nullptr);
    if (!handle) {
        printf("%%Error: no VPI handle for '%s'\n", namep);
        return -1;
    }
    s_vpi_value value;
    value.format = vpiIntVal;
    vpi_get_value(handle, &value);
    vpi_release_handle(handle);
    return value.value.integer;
}
