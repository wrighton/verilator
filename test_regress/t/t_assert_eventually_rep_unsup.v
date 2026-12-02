// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A repetition in the operand of an s_eventually of an assertion, as in the antecedent of an
// implication, is reported as unsupported

module t (
    input clk,
    input a,
    input b,
    input r
);

  int n = 0;
  assert property (@(posedge clk) s_eventually (a [= 2] |-> b)) ++n;
  else --n;
  assert property (@(posedge clk) s_eventually (a [-> 2] |-> b))
  else --n;
  assume property (@(posedge clk) s_eventually (a [*2] |-> b));
  assert property (@(posedge clk) r |-> s_eventually (a [= 2] |-> b));
  // A cover is lowered as before
  cover property (@(posedge clk) s_eventually (a [= 2] |-> b));

endmodule
