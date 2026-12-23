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
#include "verilated_syms.h"

#include "vpi_user.h"

#include <cstdint>
#include <string>

static void put(const char* namep, int value, PLI_INT32 flag) {
    std::string path = std::string{"t."} + namep;
    vpiHandle handle = vpi_handle_by_name(&path[0], nullptr);
    if (!handle) vl_fatal(__FILE__, __LINE__, "", ("No handle: " + path).c_str());
    s_vpi_value val;
    val.format = vpiIntVal;
    val.value.integer = value;
    if (flag == vpiReleaseFlag) vpi_get_value(handle, &val);
    vpi_put_value(handle, &val, nullptr, flag);
    vpi_release_handle(handle);
}

extern "C" void c_deposit(const char* namep, int value) { put(namep, value, vpiNoDelay); }
extern "C" void c_force(const char* namep, int value) { put(namep, value, vpiForceFlag); }
extern "C" void c_release(const char* namep) { put(namep, 0, vpiReleaseFlag); }
extern "C" void c_scope_write(const char* namep, int value) {
    const VerilatedScope* const scopep = Verilated::threadContextp()->scopeFind("t");
    VerilatedVar* const varp = scopep ? scopep->varFind(namep) : nullptr;
    if (!varp) vl_fatal(__FILE__, __LINE__, "", (std::string{"No variable: "} + namep).c_str());
    *static_cast<uint32_t*>(varp->datap()) = static_cast<uint32_t>(value);
}
