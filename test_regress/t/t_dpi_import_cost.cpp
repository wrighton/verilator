// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include VM_PREFIX_INCLUDE_DPI

namespace {
int s_taskCalls = 0;
}

extern "C" {

int dpi_huge_a(int a) { return a + 1; }
int dpi_huge_b(int a) { return a + 2; }
int dpi_task() {
    ++s_taskCalls;
    return 0;
}
int dpi_light(int a) { return a + s_taskCalls; }
int dpi_plain(int a) { return a + 3; }
}
