// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  bit a;
  bit b;
  bit c;

  // A later step after a sequence 'or' would reject before another operand matches
  assert property (@(posedge clk) a |-> ((b[->1]) or (##2 c) or (##3 a) or (##4 b) or (##5 c))
      ##1 a);
  assert property (@(posedge clk) a |-> ((##1 b) or (##2 c) or (##3 a) or (##4 b) or (##5 c))
      ##1 a);
  // An always operand unbounded or of a sequence is no fixed-length operand
  assert property (@(posedge clk) (always [0:1] a) or (always [0:$] b));
endmodule
