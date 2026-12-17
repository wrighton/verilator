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

#include "svdpi.h"
#include "vpi_user.h"

namespace {
void putPz(PLI_INT32 value, PLI_INT32 flags) {
    vpiHandle const handle = vpi_handle_by_name(const_cast<PLI_BYTE8*>("t.pz"), nullptr);
    s_vpi_value vpiValue{};
    vpiValue.format = vpiIntVal;
    vpiValue.value.integer = value;
    vpi_put_value(handle, &vpiValue, nullptr, flags);
    vpi_release_handle(handle);
}
}  // namespace

extern "C" void force_pz(int value) { putPz(value, vpiForceFlag); }
extern "C" void release_pz() { putPz(0, vpiReleaseFlag); }
