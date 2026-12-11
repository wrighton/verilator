// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "svdpi.h"

extern "C" void dpi_write(int n);
extern "C" void dpi_write_x(int n);

extern "C" int dpi_condition(int n) {
    static bool s_written = false;
    if (n && !s_written) {
        s_written = true;
        dpi_write(7);
    }
    return n != 0;
}

extern "C" int dpi_count() {
    static int s_count = 0;
    ++s_count;
    if (s_count == 2) dpi_write_x(11);
    return s_count;
}
