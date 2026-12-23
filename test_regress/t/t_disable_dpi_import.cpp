// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

extern "C" {
int wait_some();  // Exported task
int call_wait_some();
}

int call_wait_some() { return wait_some(); }
