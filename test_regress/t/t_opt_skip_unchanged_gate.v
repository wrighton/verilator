// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The result of large combinational logic, skipped while what it reads is unchanged, gates a
// clock and is a clock itself. The main program changes the inputs between the clock edges.
module t (
    input clk,
    input [191:0] x,
    input [191:0] y,
    input sel,
    output [15:0] rem,
    output bit [31:0] edges,
    output bit [31:0] sum,
    output bit [31:0] lsb_edges
);
  localparam bit [16:0] DIV = 17'd51329;

  wire [191:0] a = sel ? y : x;
  logic [15:0] r;
  assign rem = r;

  logic [16:0] part;
  always_comb begin
    part = 17'd0;
    for (int i = 191; i >= 0; --i) begin
      part = {part[15:0], a[i]};
      if (part >= DIV) part = part - DIV;
    end
    r = part[15:0];
  end

  logic en;
  always_latch if (!clk) en = r < DIV[16:1];
  wire gclk = clk & en;
  always @(posedge gclk) begin
    edges <= edges + 1;
    sum <= sum + 32'(r);
  end

  always @(posedge r[0]) lsb_edges <= lsb_edges + 1;
endmodule
