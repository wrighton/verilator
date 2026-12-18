// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


module t (
    input clk,
    input a,
    input b,
    input e
);
  // Merged as before where the design controls assertion actions
  assert property (@(posedge clk) sync_accept_on (b) (a [* 2] |-> always e));
  // Of a wait the merged automaton took, as before, of no report
  assert property (@(posedge clk) sync_accept_on (b) (a [-> 1] |-> e ##1 e));
  initial $assertpassoff;
endmodule
