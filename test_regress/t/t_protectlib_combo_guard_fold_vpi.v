// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Folds the bits of a word that a mask selects, a register that the VPI may write
module sub (
    input clk,
    input take,
    input [31:0] word,
    output [3:0] folded
);
  /*verilator hier_block*/
  logic [31:0] mask  /*verilator public_flat_rw*/ = 32'hffff_0000;
  always_ff @(posedge clk) if (take) mask <= word;

  logic [1:0][1:0] acc;
  assign acc[1] = word[31:30];
  always_comb begin
    acc[0] = 2'b01;
    for (int n = 0; n < 96; ++n) acc[0][n%2] = acc[0][n%2] ^ (word[(n*7)%32] & mask[n%32]);
  end
  assign folded = acc;
endmodule

module t (
    input clk,
    input take,
    input [31:0] word,
    output [3:0] folded
);
  sub folding (.*);
endmodule
