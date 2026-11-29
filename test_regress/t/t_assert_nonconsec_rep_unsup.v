// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, c, d;

  // A step after a nonconsecutive repetition that must reject, in a negated property
  assert property (@(posedge clk) not (a [= 2] ##1 b));

  // Outside an antecedent, each later match would succeed the attempt again
  assert property (@(posedge clk) c |-> d ##1 a [= 2]);
  cover property (@(posedge clk) a [= 2] ##1 b);
  cover property (@(posedge clk) a [= 1:2] ##1 b);

  // Ending a followed-by antecedent, each match starts the consequent, checked at the wrong ticks
  assert property (@(posedge clk) (c ##1 a [= 1:2]) #-# d);

  // Supported, but not counted attempt by attempt (known limit): its attempts are not told apart
  assert property (@(posedge clk) c |-> (a [= 2] ##1 b |-> d));
endmodule
