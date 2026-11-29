// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A pass action of an implication with a negated consequent of a sequence 'or' with an operand
// of several ticks is unsupported; without a pass action, the assertion is supported
module t (
    input clk,
    input a,
    input b,
    input c,
    input d,
    input e,
    input g
);
  int passes = 0;
  int fails = 0;

  // verilog_format: off
  assert property (@(posedge clk) e |-> not ((g or (c and a)) or (a ##1 b))) passes++;
  assert property (@(posedge clk) e |-> not ((c intersect a) or (a ##1 b))) passes++; else fails++;
  assert property (@(posedge clk) e |=> not (g or ((c within a) or (a ##1 b)))) passes++;
  assert property (@(posedge clk) e |-> not ((a ##[1:2] b) or c)) passes++;
  assert property (@(posedge clk) e |-> not ((g or (c and a)) or (a ##1 b) or d)) else fails++;
  // verilog_format: on
endmodule
