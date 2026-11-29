// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  logic a, b, c;
  sequence s_two;
    b ##1 c;
  endsequence
  sequence s_inner;
    s_two;
  endsequence
  sequence s_arg(x);
    x;
  endsequence
  // A first_match of a named sequence of more than one tick, also through another named
  // sequence or an actual argument, is not a boolean (IEEE 1800-2023 16.9.8)
  assert property (@(posedge clk) a |-> always [0:2] first_match(s_two));
  assert property (@(posedge clk) a |-> s_always [0:2] first_match(s_inner));
  assert property (@(posedge clk) a |-> always [0:2] first_match(s_arg(s_two)));
endmodule
