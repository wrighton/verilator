// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, r;
  property p_goto;
    sync_reject_on (r) (b [-> 1]);
  endproperty
  property p_goto_wrap;
    p_goto;
  endproperty
  // An abort of a property of several ticks through a named property or the clock of its
  // procedure, which Verilator does not lower there
  assert property (@(posedge clk) p_goto_wrap);
  always @(posedge clk) assert property (accept_on (r) (a ##1 b));
endmodule
