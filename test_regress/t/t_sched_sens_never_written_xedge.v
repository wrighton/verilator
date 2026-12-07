// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With --x-initial-edge, the transition from X at time 0 of variables never written is an edge

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic clk = 0;
  logic en = 1;
  logic x_neg;
  logic x_pos;
  logic x_iff;
  logic [3:0] x_change;
  logic x_mixed;
  int n_neg = 0;
  int n_pos = 0;
  int n_iff = 0;
  int n_change = 0;
  int n_mixed = 0;
  always @(negedge x_neg) n_neg++;
  always @(posedge x_pos) n_pos++;
  always @(negedge x_iff iff en) n_iff++;
  always @(x_change) n_change++;
  always @(posedge clk or negedge x_mixed) n_mixed++;
  logic x_draw;
  int n_draw = 0;
  // verilator lint_off SIDEEFFECT
  always @(negedge x_draw iff ($urandom_range(1) == 1)) n_draw++;
  // verilator lint_on SIDEEFFECT

  initial begin
    #1;
    `checkd(n_neg, 1);
    `checkd(n_pos, 0);
    `checkd(n_iff, 1);
    `checkd(n_change, 1);
    `checkd(n_mixed, 1);
    if (n_draw > 1) `stop;
    clk = 1;
    #1;
    `checkd(n_neg, 1);
    `checkd(n_mixed, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
