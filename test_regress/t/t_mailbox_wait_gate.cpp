// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

static int s_count = 0;  // Calls of dpi_count()

extern "C" int dpi_count() { return s_count++ < 0 ? -1 : 0; }

extern "C" int dpi_zero() { return 0; }
