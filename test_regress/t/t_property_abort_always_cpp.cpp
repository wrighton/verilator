// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated.h"

// An assertion control from C++, which the design does not show
extern "C" void control(int controlType) {
    Verilated::threadContextp()->assertCtl(controlType, VerilatedAssertType_t{1},
                                           VerilatedAssertDirectiveType_t{1});
}
