// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Combinational logic reading a vector written under many clocks, so the test of the triggers
// that run it reads many words of the trigger vector
module comb #(
    parameter int K = 1,
    parameter int J = 0
) (
    input logic [K-1:0] bus,
    input logic clk,
    input logic d,
    output logic y,
    output logic o
);
  /*verilator no_inline_module*/
  logic q;
  always_ff @(posedge clk) q <= d ^ o;
  always_comb y = ^(bus >> J) ^ q;
  always_ff @(posedge clk) o <= y;
endmodule

module t #(
    parameter int K = 4096,
    parameter int M = 64
) (
    input logic [K-1:0] clks,
    input logic [M-1:0] cjs,
    input logic d,
    output logic [M-1:0] y,
    output logic [M-1:0] o
);
  logic [K-1:0] bus;
  for (genvar i = 0; i < K; ++i) begin : gk
    always_ff @(posedge clks[i]) bus[i] <= d ^ bus[(i+1)%K];
  end
  for (genvar j = 0; j < M; ++j) begin : gm
    comb #(
        .K(K),
        .J(j % 4)
    ) u (
        .bus(bus),
        .clk(cjs[j]),
        .d(d),
        .y(y[j]),
        .o(o[j])
    );
  end
endmodule
