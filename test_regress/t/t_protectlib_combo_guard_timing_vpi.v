// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input [7:0] in,
    output [7:0] o,
    output [7:0] w
);
  sub u (
      .clk,
      .i(in),
      .o,
      .w
  );
  // This model suspends too, so that its build links the timing runtime the library needs
  initial @(posedge clk);
endmodule

module sub (
    input clk,
    input [7:0] i,
    output [7:0] o,
    output logic [7:0] w
);
  /*verilator hier_block*/
  // A write through the VPI here changes what a suspended process reads when it resumes
  logic [7:0] st  /*verilator public_flat_rw*/ = 8'h10;
  logic [7:0] seen = 8'h0;
  always begin
    @(posedge clk);
    seen = seen + st;
  end
  assign o = i ^ 8'h5a;
  assign w = seen;
endmodule
