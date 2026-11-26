// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input clk,
    input d
);
endmodule

module t (
    input clk
);
  logic d;
  sub ordered (posedge clk, d);
  sub named (.clk(negedge clk or posedge d), .d(d));
endmodule
