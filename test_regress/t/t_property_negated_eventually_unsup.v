// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input a,
    input b,
    input c
);
  assert property (@(posedge clk) not (b |-> s_eventually c));
  // Not negated
  assert property (@(posedge clk) b |-> s_eventually !c);
endmodule
