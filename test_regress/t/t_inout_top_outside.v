// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module Echo (
    input logic [3:0] value,
    input logic [3:0] back,
    output logic [3:0] forth,
    output logic [3:0] out
);
  // A loop through the ports of the instance, though not through the values
  always_comb begin
    out = back;
    forth = value;
  end
endmodule

module t (
    input clk,
    input en,
    input [7:0] value,
    input [7:0] bit_en,
    inout wire [7:0] whole,
    inout wire [7:0] each,
    inout wire [69:0] wide,
    inout wire [3:0] pulled,
    input [38:0] some_en,
    inout wire [38:0] some,
    input [69:0] many_en,
    inout wire [69:0] many,
    output wire [7:0] whole_o,
    output wire [7:0] each_o,
    output wire [69:0] wide_o,
    output wire [3:0] pulled_o,
    output logic [3:0] echo_o,
    output logic [7:0] count
);

  // Driven as a whole
  assign whole = en ? value : 8'bz;
  assign whole_o = whole;

  // Each bit driven by an enable of its own
  for (genvar i = 0; i < 8; ++i) begin : g_each
    assign each[i] = bit_en[i] ? value[i] : 1'bz;
  end
  assign each_o = each;

  for (genvar i = 0; i < 39; ++i) begin : g_some
    assign some[i] = some_en[i] ? value[i%8] : 1'bz;
  end
  for (genvar i = 0; i < 70; ++i) begin : g_many
    assign many[i] = many_en[i] ? value[i%8] : 1'bz;
  end

  // Wider than the other signals of a library's wrapper
  assign wide = en ? {62'h155, value} : 70'bz;
  assign wide_o = wide;

  // One where nothing drives
  assign pulled = en ? value[3:0] : 4'bz;
  for (genvar i = 0; i < 4; ++i) begin : g_pulled
    pullup (pulled[i]);
  end
  assign pulled_o = pulled;

  wire [3:0] loop;
  Echo echo (
      .value(value[3:0]),
      .back(loop),
      .forth(loop),
      .out(echo_o)
  );

  always_ff @(posedge clk) count <= count + value;

endmodule
