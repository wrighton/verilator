// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  bit clk = 0;
  logic [31:0] zero;
  logic [99:0] wide;
  logic signed [6:0] negative;
  int count;

  outer u_outer (.*);

  initial begin
    #1;
    `checkh(zero, 32'h0);
    `checkh(wide, 100'h9_0123_4567_89ab_cdef);
    `checkd(negative, -7'sd5);
    `checkd(count, 0);
    clk = 1;
    #1;
    `checkh(zero, 32'h0);
    `checkh(wide, 100'h9_0123_4567_89ab_cdef);
    `checkd(negative, -7'sd5);
    `checkd(count, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module outer (
    input bit clk,
    output logic [31:0] zero,
    output logic [99:0] wide,
    output logic signed [6:0] negative,
    output int count
);
  /*verilator hier_block*/
  inner u_inner (.*);
endmodule

module inner (
    input bit clk,
    output logic [31:0] zero,
    output logic [99:0] wide,
    output logic signed [6:0] negative,
    output int count
);
  /*verilator hier_block*/
  assign zero = 0;
  assign wide = 100'h9_0123_4567_89ab_cdef;
  assign negative = -5;
  // Beside the constants, an output that changes
  always_ff @(posedge clk) count <= count + 1;
endmodule
