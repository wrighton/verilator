// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

#include "svdpi.h"

extern "C" void dpi_add_plusarg() {
    const char* argv[] = {"", "+gating_late_arg"};
    Verilated::commandArgsAdd(2, argv);
}
