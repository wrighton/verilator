// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  localparam logic [2:0] PX = 3'bx01;
  logic [7:0] v;
  logic o;
  initial begin
    // A range bound with X or Z bits gives no width
    o = v[PX:0];
  end
endmodule
