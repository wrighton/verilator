// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A zero min count in a nonconsecutive repetition range is IEEE-legal (IEEE 1800-2023 16.9.2),
// supported only where the attempts of the property are told apart, as before a later element

module t;
  bit clk;
  bit a;
  bit b;
  bit c;

  // Unsupported: a consequent of an empty match
  assert property (@(posedge clk) a |-> b [= 0: 2]);
  assert property (@(posedge clk) a |-> ##1 b [= 0: 2]);
  // Unsupported: in a negated property
  assert property (@(posedge clk) not (b [= 0: 2] ##0 c));

  // Supported
  assert property (@(posedge clk) a |-> b [= 0: 2] ##0 c);
endmodule
