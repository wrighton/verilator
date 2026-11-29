// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Only an unused generate branch and parameter defaults of a block use these
typedef logic [5:0] unit6_t;
localparam int UNIT_W = 6;
function automatic int unit_fn(int i);
  return i + 1;
endfunction
