// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Input combinational logic reading a top level input, and a real public variable such logic
// writes, which have no change detection, so their readers run at the first iteration

module t (
    input logic [7:0] i
);
  real r  /*verilator public_flat_rw*/;
  int n;
  assign r = real'(i) * 1.5 + 2.0;
  always_comb n = int'(r) + 1;
  initial begin
    #1;
    if (r != 2.0) $stop;
    if (n != 3) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
