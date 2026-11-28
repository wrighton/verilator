// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A sequence method of an unclocked sequence with no clock to infer from its context, and no
// default clocking (IEEE 1800-2023 16.13.6, 16.9.3)

module t (
  input clk,
  input rst
);
  logic a, b;
  int n;
  // Without a clock, the cycle delay of the sequence can be reported as well
  // (IEEE 1800-2023 14.11)
  sequence s;
    a ##1 b;
  endsequence
  initial begin
    wait (s.triggered);
    n = 1;
  end
  // A procedure with more than one event has no inferred clock (IEEE 1800-2023 16.14.6)
  sequence s2;
    a ##1 b;
  endsequence
  always @(posedge clk or posedge rst) if (s2.triggered) n = 2;
endmodule
