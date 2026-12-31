// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Tracing a variable of nested unpacked unions, each level with 8 members of the one below, takes
// time linear in the number of types. Only verilated, as the C++ compiler takes time exponential in
// the nesting.
typedef union {
  logic [7:0] tag;
  int i;
} uu0_t;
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
module t;
  uu11_t u;

  initial begin
    u.tag = 8'h5a;
    `checkh(u.tag, 8'h5a);
    u.h.g.f.e.d.c.b.a.h.g.f.i = 32'h1234_56a5;
    `checkh(u.h.g.f.e.d.c.b.a.h.g.f.i, 32'h1234_56a5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
