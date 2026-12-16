// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input logic [7:0] a,
    input logic b,
    output logic [7:0] y,
    output logic v,
    output logic f
);

  // An 'always @*' blocking write of a variable it also reads, and a nonblocking assignment to
  // that variable: still unsupported
  logic [7:0] tmp;
  always @* begin
    tmp = a + 8'd1;
    y = tmp;
  end
  always @(posedge clk) tmp <= 8'h80;

  // An 'always @*' blocking write, and a nonblocking assignment: still unsupported
  always @* v = ~b;
  always @(posedge clk) v <= a[0];

  // A variable an 'always_ff' writes, also written by another process (IEEE 1800-2023 9.2.2.4)
  always_ff @(posedge clk) f <= a[1];
  always @(b) f = b;

endmodule
