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

// Functions for a design to force, release, write and read its signals through the VPI

#include "TestVpi.h"
#include "svdpi.h"
#include "vpi_user.h"

#include <cstdio>
#include <cstdlib>

static vpiHandle handle(const char* namep) {
    const vpiHandle objp = vpi_handle_by_name(const_cast<PLI_BYTE8*>(namep), NULL);
    if (!objp) {
        printf("%%Error: cannot find %s\n", namep);
        std::exit(1);
    }
    return objp;
}

extern "C" void vpi_force(const char* namep, const char* hexp) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = vpiHexStrVal;
    value.value.str = const_cast<PLI_BYTE8*>(hexp);
    vpi_put_value(objp, &value, NULL, vpiForceFlag);
}

extern "C" void vpi_deposit(const char* namep, const char* hexp) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = vpiHexStrVal;
    value.value.str = const_cast<PLI_BYTE8*>(hexp);
    vpi_put_value(objp, &value, NULL, vpiNoDelay);
}

extern "C" void vpi_release(const char* namep) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = vpiHexStrVal;
    vpi_put_value(objp, &value, NULL, vpiReleaseFlag);
}

extern "C" int vpi_read(const char* namep) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = vpiIntVal;
    vpi_get_value(objp, &value);
    return value.value.integer;
}
