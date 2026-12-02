// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The automaton of attempt groups of an s_always[1:n] of a boolean after an antecedent of
// several matches has n states for its range, past the four of the antecedent, so its size is
// linear in n; one of more states than the groups take keeps the merged automaton, with a note

module t (
    input clk
);
  bit b;
  bit c;
  bit d;
  // 12 states
  assert property (@(posedge clk) (b ##[1:2] c) |-> s_always[1:8] d);
  // 36 states
  assert property (@(posedge clk) (b ##[1:2] c) |-> s_always[1:32] d);
  // Over the limit of the groups
  assert property (@(posedge clk) (b ##[1:2] c) |-> s_always[1:128] d);
endmodule
