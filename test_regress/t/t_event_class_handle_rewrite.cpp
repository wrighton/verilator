// -*- mode: C++; c-file-style: "cc-mode" -*-
//
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

#include "verilated_timing.h"

#include "Vt_event_class_handle_rewrite__Dpi.h"

int evaluated_count() { return static_cast<int>(VlDynamicTriggerScheduler::evaluatedForTest()); }
