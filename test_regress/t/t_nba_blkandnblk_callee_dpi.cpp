// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "svdpi.h"

extern "C" void fw(svBit v);

// Context import: calls the export in the caller's scope
extern "C" void call_fw(svBit v) { fw(v); }
