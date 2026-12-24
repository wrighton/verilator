// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Nested unpacked unions, each level with two members of the one below, verilate in time linear
// in the nesting
typedef union {
  logic [7:0] tag;
  int i;
} uu0_t;
typedef union {
  uu0_t a, b;
  logic [7:0] tag;
} uu1_t;
typedef union {
  uu1_t a, b;
  logic [7:0] tag;
} uu2_t;
typedef union {
  uu2_t a, b;
  logic [7:0] tag;
} uu3_t;
typedef union {
  uu3_t a, b;
  logic [7:0] tag;
} uu4_t;
typedef union {
  uu4_t a, b;
  logic [7:0] tag;
} uu5_t;
typedef union {
  uu5_t a, b;
  logic [7:0] tag;
} uu6_t;
typedef union {
  uu6_t a, b;
  logic [7:0] tag;
} uu7_t;
typedef union {
  uu7_t a, b;
  logic [7:0] tag;
} uu8_t;
typedef union {
  uu8_t a, b;
  logic [7:0] tag;
} uu9_t;
typedef union {
  uu9_t a, b;
  logic [7:0] tag;
} uu10_t;
typedef union {
  uu10_t a, b;
  logic [7:0] tag;
} uu11_t;
typedef union {
  uu11_t a, b;
  logic [7:0] tag;
} uu12_t;
typedef union {
  uu12_t a, b;
  logic [7:0] tag;
} uu13_t;
typedef union {
  uu13_t a, b;
  logic [7:0] tag;
} uu14_t;
typedef union {
  uu14_t a, b;
  logic [7:0] tag;
} uu15_t;
typedef union {
  uu15_t a, b;
  logic [7:0] tag;
} uu16_t;
typedef union {
  uu16_t a, b;
  logic [7:0] tag;
} uu17_t;
typedef union {
  uu17_t a, b;
  logic [7:0] tag;
} uu18_t;
typedef union {
  uu18_t a, b;
  logic [7:0] tag;
} uu19_t;
typedef union {
  uu19_t a, b;
  logic [7:0] tag;
} uu20_t;
typedef union {
  uu20_t a, b;
  logic [7:0] tag;
} uu21_t;
typedef union {
  uu21_t a, b;
  logic [7:0] tag;
} uu22_t;
typedef union {
  uu22_t a, b;
  logic [7:0] tag;
} uu23_t;
typedef union {
  uu23_t a, b;
  logic [7:0] tag;
} uu24_t;
typedef union {
  uu24_t a, b;
  logic [7:0] tag;
} uu25_t;
typedef union {
  uu25_t a, b;
  logic [7:0] tag;
} uu26_t;
typedef union {
  uu26_t a, b;
  logic [7:0] tag;
} uu27_t;
typedef union {
  uu27_t a, b;
  logic [7:0] tag;
} uu28_t;
typedef union {
  uu28_t a, b;
  logic [7:0] tag;
} uu29_t;
typedef union {
  uu29_t a, b;
  logic [7:0] tag;
} uu30_t;

module t (
    input logic clk,
    input logic [7:0] d,
    output logic [7:0] o,
    output logic [7:0] o2
);
  uu30_t v;
  always_ff @(posedge clk) v.a.b.tag <= d;
  assign o = v.tag;
  // Also as a local variable
  always_comb begin
    automatic uu30_t l = v;
    o2 = l.b.a.tag;
  end
endmodule
