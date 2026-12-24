// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input logic clk,
    input logic [7:0] in,
    input logic [7:0] other,  // Changes, but not an input of the block
    output logic [7:0] out
);
  real r;
  sub u (
      .clk,
      .in(in & {8{other != 8'hff}}),
      .out,
      .r
  );
endmodule

module sub (
    input logic clk,
    input logic [7:0] in,
    output logic [7:0] out,
    output real r
);
  /*verilator hier_block*/
  assign out = in;
  always @(posedge clk) $stop;
  assign r = 0.0;
endmodule
