// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input a,
    input b,
    input c
);
  int passes = 0;
  // A bounded ranged cycle delay before a goto, nonconsecutive or unbounded repetition, or an
  // unbounded cycle delay, whose element can fail, or of a property counting its passes
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]));
  assert property (@(posedge clk) c |=> ##[1:3] (a ##1 b [-> 1:2]));
  assert property (@(posedge clk) c |-> ##[1:3] (b [-> 1] ##1 a));
  assert property (@(posedge clk) c |-> ##[0:5] (a throughout b [-> 1]));
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [* 1:$]));
  assert property (@(posedge clk) c |-> ##[1:2] (a ##[1:$] b));
  assert property (@(posedge clk) c |-> ##[1:3] b [-> 1]) passes++;
  cover property (@(posedge clk) c |-> ##[1:3] b [-> 1]);
  assert property (@(posedge clk) (a ##[1:3] b [-> 1]) |-> c);
  // Negated, as the matches of the operand are its failures
  assert property (@(posedge clk) c |-> not (1 ##[1:3] b [-> 1]));
endmodule
