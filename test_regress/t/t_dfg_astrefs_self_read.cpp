// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

extern "C" int dpi_twice(int x) { return 2 * x; }

// Counts its calls since the last reset, up to 7
static int s_count = 0;
extern "C" int dpi_step(int reset) {
    if (reset) {
        s_count = 0;
    } else if (s_count < 7) {
        ++s_count;
    }
    return s_count;
}
