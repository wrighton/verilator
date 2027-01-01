// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "svdpi.h"

extern "C" {
void see();
int get();
}

static svScope s_scope;
extern "C" void set_scope() { s_scope = svGetScope(); }

// Called by $c
void cpp_see() {
    svSetScope(s_scope);
    see();
}
int cpp_get() {
    svSetScope(s_scope);
    return get();
}
