// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input b,
    input c,
    input d
);
  // A bounded ranged cycle delay in a sequence prefix before an element that can match empty,
  // either delay with a minimum of 0: the empty match ends the sequence a cycle earlier, or not
  // at all (IEEE 1800-2023 16.9.2.1)
  assert property (@(posedge clk) c |-> (1'b1 ##[1:2] b [* 0:1]) ##0 d);
  assert property (@(posedge clk) c |-> (1'b1 ##[0:2] b [* 0:1]) ##1 d);
endmodule
