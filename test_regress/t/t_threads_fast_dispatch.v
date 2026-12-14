// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module lane (
    input logic clk,
    input logic [31:0] seed,
    output logic [31:0] acc
);
  logic [31:0] r = 32'd0;
  always_ff @(posedge clk) begin
    logic [31:0] x;
    x = r ^ seed;
    for (int i = 0; i < 64; ++i) x = (x * 32'h0100_0193) ^ (x >> 7) ^ i;
    r <= x;
  end
  assign acc = r;
endmodule

module t (
    input logic clk,
    input logic [31:0] seed,
    output logic [31:0] out_a,
    output logic [31:0] out_b
);
  lane u_a (
      .clk(clk),
      .seed(seed),
      .acc(out_a)
  );
  lane u_b (
      .clk(clk),
      .seed(seed ^ 32'h5a5a_a5a5),
      .acc(out_b)
  );
endmodule
