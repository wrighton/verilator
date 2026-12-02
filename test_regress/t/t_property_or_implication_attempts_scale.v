// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The obligations of one implication that begin on different ticks of its range end on the same
// tick here, so the states of an attempt group grow with the length of the range, and not with
// the number of sets of ticks an obligation can begin on

module t (
    input clk,
    input [3:0] in
);
  property either(int LEN);
    @(posedge clk) (##[1:LEN] in[0] |=> in[2] [-> 1]) or in[1] ##1 in[3];
  endproperty

  assert property (either(4));
  assert property (either(13));
endmodule
