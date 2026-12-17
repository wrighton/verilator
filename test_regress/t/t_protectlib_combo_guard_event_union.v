// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A named event in another module of the files the library is verilated from
module other;
  event e;
endmodule

// An unpacked type whose members share types many levels deep, so that a search for an
// event in it that looked at each path through the members would not end
typedef logic [7:0] uu0_t;
typedef union {
  uu0_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu1_t;
typedef union {
  uu1_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu2_t;
typedef union {
  uu2_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu3_t;
typedef union {
  uu3_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu4_t;
typedef union {
  uu4_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu5_t;
typedef union {
  uu5_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu6_t;
typedef union {
  uu6_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu7_t;
typedef union {
  uu7_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu8_t;
typedef union {
  uu8_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu9_t;
typedef union {
  uu9_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu10_t;
typedef union {
  uu10_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu11_t;
typedef union {
  uu11_t a, b, c, d, e, f, g, h;
  logic [7:0] tag;
} uu12_t;

module sub (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real rout
);
  // The real output keeps the caller from reusing the results of the combinational update
  assign rout = real'(din);
  function automatic int gettag(input uu12_t q);
    /*verilator public*/
    return int'(q.tag);
  endfunction
  always @(posedge clk) dout <= din;
endmodule
