// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The automaton of attempt groups of an implication of a boolean after a ranged delay, an
// operand of a property 'or', has the states of the ticks of the range, each with the
// obligations pending, which its consequent ends together, so its size is linear in the range

module t (
    input clk
);
  bit x;
  bit en;
  bit y;
  // 29 states
  assert property (@(posedge clk) (##[8:9] x |-> x throughout en [-> 1])
                                  or (##[8:9] !x |-> !x throughout en [-> 1]));
  // 30 states
  assert property (@(posedge clk) (##[5:10] x |=> ($stable(x) == 0) throughout !en [-> 1]) or y);
endmodule
