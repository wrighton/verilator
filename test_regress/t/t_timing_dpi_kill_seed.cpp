// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include <svdpi.h>

extern "C" {
// Declared as Verilator's generated header declares an exported task
void sv_join();
int c_join_in_sv();
int c_returned();
}

static int s_returned = 0;

int c_join_in_sv() {
    sv_join();
    s_returned = 1;
    return svIsDisabledState();
}

int c_returned() { return s_returned; }
