// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A path starting at a generate block named like the module is not one from the module

module leaf #(
    parameter int P = 9
);
  logic [P-1:0] x;
endmodule

module t;
  leaf #(.P(22)) one ();
  if (1) begin : t
    leaf #(.P(5)) one ();
  end
  if ($bits(t.one.x) == 5) begin : g
  end
endmodule
