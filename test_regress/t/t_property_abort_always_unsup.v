// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


// An implication into an operator of a sequence too large to tell its attempts apart, under an
// implication, falls back to the automaton merging them, here then Unsupported

module t (
    input clk
);
  logic a, b, c, e;
  assert property (@(posedge clk) a [-> 2] |-> ((##[0:2] b |-> ((a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]))) or e));
  assert property (@(posedge clk) a [-> 2] |-> ((##[0:2] b |-> ((a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]) ##0 (a [* 1:2] or c [* 1:2]))) or e));
endmodule
