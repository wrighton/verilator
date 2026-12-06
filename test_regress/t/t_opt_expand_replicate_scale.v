// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t #(
    parameter int N = 64
) (
    input [15:0] a,
    input [16:0] b,
    output [N*16-1:0] o,
    output [N*17-1:0] p
);
  // Copies within words, and copies straddling them
  assign o = {N{a}};
  assign p = {N{b}};
endmodule
