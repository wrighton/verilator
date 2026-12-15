// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include VM_PREFIX_INCLUDE_DPI

extern "C" {
int dpi_big_a(int a) { return a + 1; }
int dpi_big_b(int a) { return a + 2; }
}
