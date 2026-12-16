// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A concatenation whose items' elements are converted is not yet evaluated as a constant
module t #(
    parameter bit [7:0] P8[$] = '{8'hff, 8'h12},
    parameter int PR[$][0:1] = '{'{1, 2}, '{3, 4}}
);
  // verilator lint_off WIDTHTRUNC
  localparam bit [3:0] L4[$] = {P8};
  // verilator lint_on WIDTHTRUNC
  localparam int LR[$][1:0] = {PR};
  int a;
  initial a = L4[0] + LR[0][1];
endmodule
