// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The automaton of attempt groups of a property 'and' of b[->n] and an implication has two
// copies of the goto repetition, one beside the consequent, so its size is linear in n; one of
// more states than the groups take keeps the merged automaton, with a note

module t (
    input clk
);
  bit a;
  bit b;
  bit c;
  bit e;
  // 9 states
  assert property (@(posedge clk) (b [-> 2]) and (a |-> (c ##1 e)));
  // 21 states
  assert property (@(posedge clk) (b [-> 8]) and (a |-> (c ##1 e)));
  // Over the limit of the groups
  assert property (@(posedge clk) (b [-> 32]) and (a |-> (c ##1 e)));
endmodule
