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
#include "svdpi.h"
#include "vpi_user.h"

#include <cstdio>
#include <cstdlib>
#include <string>

static vpiHandle handle(const char* namep) {
    const std::string fullname = std::string("t.u_sub.") + namep;
    const vpiHandle objp = vpi_handle_by_name(const_cast<PLI_BYTE8*>(fullname.c_str()), NULL);
    if (!objp) {
        printf("%%Error: cannot find %s\n", fullname.c_str());
        std::exit(1);
    }
    return objp;
}

static void check(const char* namep, int size, const char* hexp) {
    const TestVpiHandle objp = handle(namep);
    s_vpi_value value;
    value.format = vpiHexStrVal;
    vpi_get_value(objp, &value);
    const int gotSize = vpi_get(vpiSize, objp);
    if (std::string{value.value.str} != hexp || gotSize != size) {
        printf("%%Error: %s: got=%s size=%d exp=%s size=%d\n", namep, value.value.str, gotSize,
               hexp, size);
        std::exit(1);
    }
}

extern "C" void vpi_check(int forced) {
    check("rw_narrow", 2, "2");
    check("rw_wide", 95, "5123456789abcdef01234567");
    check("ro_value", 7, "2b");
    check("force_value", 7, forced ? "2a" : "11");
}

static void put(int flags) {
    const TestVpiHandle objp = handle("force_value");
    s_vpi_value value;
    value.format = vpiIntVal;
    value.value.integer = 0x2a;
    vpi_put_value(objp, &value, NULL, flags);
}

extern "C" void vpi_force() { put(vpiForceFlag); }
extern "C" void vpi_release() { put(vpiReleaseFlag); }
