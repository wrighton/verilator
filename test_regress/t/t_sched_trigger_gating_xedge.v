// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// With --x-initial-edge, the first evaluation sees an edge from X to the value each sensitivity
// has then: a posedge where it is 1, a negedge where it is 0, also of expressions of variables
// nothing writes before it

module t;
  // Not written before the first evaluation, so the expression is 1 then
  bit [6:0] a;
  bit [6:0] b;
  int n_rise = 0;
  int n_fall = 0;
  always @(posedge ((a + b) == 7'd0))++n_rise;
  always @(negedge ((a + b) == 7'd0))++n_fall;

  initial begin
    #1;
    `checkd(n_rise, 1);
    `checkd(n_fall, 0);
    // Later edges are seen as usual
    a = 7'd3;
    #1;
    `checkd(n_rise, 1);
    `checkd(n_fall, 1);
    a = 7'd0;
    #1;
    `checkd(n_rise, 2);
    `checkd(n_fall, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
