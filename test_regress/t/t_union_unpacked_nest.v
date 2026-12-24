// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A variable of nested unpacked unions, each level with two members of the one below, starts as
// the default of its first member (IEEE 1800-2023 7.3), and verilates in time linear in the
// nesting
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
typedef struct {
  logic [7:0] c;
  logic [63:0] q;
} sq_t;
typedef union {
  int i;
  sq_t s;
  logic [94:0] w;
} mix_t;

module t;
  uu18_t deep;
  mix_t mix;
  mix_t arr[3];

  initial begin
    `checkh(deep.tag, 8'h00);
    `checkh(deep.a.b.a.tag, 8'h00);
    `checkh(mix.i, 0);
    `checkh(mix.s.q, 64'h0);
    `checkh(mix.w, 95'h0);
    `checkh(arr[2].w, 95'h0);
    deep.a.a.tag = 8'h5a;
    `checkh(deep.tag, 8'h5a);
    `checkh(deep.b.b.a.tag, 8'h5a);
    mix.w = 95'h1234_5678_9abc_def0_1357_2468;
    `checkh(mix.i, 32'h1357_2468);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
