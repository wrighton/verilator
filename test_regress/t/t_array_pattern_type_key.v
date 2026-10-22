// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Data type keys in array assignment patterns (IEEE 1800-2023 10.9.1)

package pkg;
  typedef int int_t;
  typedef logic [6:0] u7_t;
  typedef bit [32:0] u33_t;
  typedef enum {RED, GREEN, BLUE} color_t;
  typedef struct {
    int a;
    byte b;
    shortint c;
  } s_t;
  typedef struct packed {
    byte x;
    u7_t y;
  } ps_t;
  typedef int row_t[3];
endpackage

module sub #(
    parameter int P[3] = '{default: 0}
);
endmodule

module t;
  typedef int int_t;

  int arr[4] = '{1: 9, int: 7};
  int_t arr_typedef[3:1] = '{2: 1, int: 2};
  // An index key takes precedence over a data type key, which takes precedence over default
  byte arr_default[4] = '{0: 8'd1, byte: 8'd2, default: 8'd3};
  // A data type key not matching the element type does not apply
  byte arr_unmatched[2] = '{int: 5, default: 8'd4};
  // Data type keys apply to the elements of aggregate elements through default
  int arr_nested[2][3] = '{int: 6, default: 0};
  bit [6:0] vec = '{3: 1'b1, bit: 1'b0};
  logic [4:0] vec4 = '{logic: 1'b1};
  shortint packed_elems[2:0] = '{0: 16'h11, shortint: 16'h22};
  // Elements of a 4-state vector are logic, keeping X and Z
  localparam logic [3:0] XZ = '{1'bx, 1'bz, 1'b0, 1'b1};
  localparam logic [3:0] XZ_KEY = '{3: 1'bz, logic: 1'bx};
  // A data type key of the elements of a packed vector, with a default
  logic [3:0] vec_dflt = '{logic: 1, default: 0};

  localparam int LP[4] = '{1: 7, int: 3};
  sub #(.P('{0: 1, int: 2})) u_sub ();

  initial begin
    // Index keys take precedence over type keys, which take precedence over default
    automatic int a[4] = '{int: 1};
    automatic int b[0:3] = '{0: 5, byte: 2, default: 9};
    automatic int c[3:1] = '{2: 4, int: 6, default: 9};
    automatic byte d[2] = '{int: 1, default: 8};
    `checkh(a[0], 1);
    `checkh(a[3], 1);
    `checkh(b[0], 5);
    `checkh(b[1], 9);
    `checkh(b[3], 9);
    `checkh(c[3], 6);
    `checkh(c[2], 4);
    `checkh(c[1], 6);
    `checkh(d[0], 8'd8);
    `checkh(d[1], 8'd8);
    `checkh(LP[0], 3);
    `checkh(LP[1], 7);
    `checkh(LP[3], 3);
    `checkh(u_sub.P[0], 1);
    `checkh(u_sub.P[1], 2);
    `checkh(u_sub.P[2], 2);
  end

  initial begin
    // The last matching type key applies; typedefs match their types
    automatic int e[2] = '{int: 1, int: 2};
    automatic shortint f[3] = '{int: 1, shortint: 2, default: 3};
    automatic int g[2] = '{pkg::int_t: 11};
    automatic pkg::int_t h[2] = '{int: 12};
    automatic bit signed [7:0] bs[2] = '{byte: 8'h7c};
    automatic pkg::color_t col[3] = '{2: pkg::RED, pkg::color_t: pkg::BLUE};
    automatic real r[3] = '{1: 2.5, real: 1.5};
    `checkh(e[0], 2);
    `checkh(e[1], 2);
    `checkh(f[0], 16'd2);
    `checkh(f[2], 16'd2);
    `checkh(g[1], 11);
    `checkh(h[1], 12);
    `checkh(bs[1], 8'h7c);
    `checkh(col[0], pkg::BLUE);
    `checkh(col[2], pkg::RED);
    `checkr(r[0], 1.5);
    `checkr(r[1], 2.5);
    `checkr(r[2], 1.5);
  end

  initial begin
    // Odd widths, packed arrays, and values computed at run time
    int v;
    pkg::u7_t p7[2:4];
    pkg::u33_t p33[2];
    logic [2:0][6:0] pk;
`ifdef VERILATOR
    v = $c32("0x55");
`else
    v = 'h55;
`endif
    p7 = '{3: 7'h11, pkg::u7_t: v[6:0]};
    p33 = '{pkg::u33_t: {v[0], 32'hdeadbeef}};
    pk = '{pkg::u7_t: v[6:0] + 7'd1};
    `checkh(p7[2], 7'h55);
    `checkh(p7[3], 7'h11);
    `checkh(p7[4], 7'h55);
    `checkh(p33[1], 33'h1deadbeef);
    `checkh(pk, {3{7'h56}});
  end

  initial begin
    // Type keys not matching an aggregate element apply within it
    automatic pkg::s_t s1[2] = '{int: 5, byte: 6, default: 0};
    automatic pkg::s_t s2[2] = '{int: 5, byte: 6, shortint: 7};
    automatic pkg::s_t s3[2] = '{1: '{1, 2, 3}, pkg::s_t: '{4, 5, 6}, int: 9};
    automatic int m1[2][3] = '{int: 4};
    automatic int m2[1:2][3] = '{2: '{default: 1}, int: 4};
    automatic pkg::ps_t [1:0] ps1 = '{byte: 8'h11, default: 0};
    automatic pkg::ps_t ps2[2] = '{byte: 8'h22, pkg::u7_t: 7'h3};
    // A default applies to the element whole when no type key matches inside it
    automatic pkg::row_t r = '{1, 2, 3};
    automatic pkg::row_t w1[2] = '{real: 1.0, default: r};
    automatic pkg::s_t s0 = '{7, 8, 9};
    automatic pkg::s_t w2[2] = '{real: 1.0, default: s0};
    automatic int w3[2][3] = '{byte: 1, default: '{4, 5, 6}};
    // A type key matching inside an element applies before the default
    automatic int w5[2][3] = '{int: 9, default: '{default: 0}};
    `checkh(s1[1].a, 5);
    `checkh(s1[1].b, 8'd6);
    `checkh(s1[1].c, 16'd0);
    `checkh(s2[0].a, 5);
    `checkh(s2[0].b, 8'd6);
    `checkh(s2[0].c, 16'd7);
    `checkh(s3[0].a, 4);
    `checkh(s3[0].c, 16'd6);
    `checkh(s3[1].a, 1);
    `checkh(m1[1][2], 4);
    `checkh(m2[1][0], 4);
    `checkh(m2[2][2], 1);
    `checkh(ps1, {8'h11, 7'h0, 8'h11, 7'h0});
    `checkh(ps2[1], {8'h22, 7'h3});
    `checkh(w1[1][2], 3);
    `checkh(w2[0].b, 8'd8);
    `checkh(w3[1][0], 4);
    `checkh(w5[0][1], 9);
  end

  initial begin
    `checkh(vec_dflt, 4'b1111);
    `checkh(arr[0], 7);
    `checkh(arr[1], 9);
    `checkh(arr[2], 7);
    `checkh(arr[3], 7);
    `checkh(arr_typedef[3], 2);
    `checkh(arr_typedef[2], 1);
    `checkh(arr_typedef[1], 2);
    `checkh(arr_default[0], 8'd1);
    `checkh(arr_default[1], 8'd2);
    `checkh(arr_default[3], 8'd2);
    `checkh(arr_unmatched[0], 8'd4);
    `checkh(arr_unmatched[1], 8'd4);
    foreach (arr_nested[i, j]) `checkh(arr_nested[i][j], 6);
    `checkh(vec, 7'b0001000);
    `checkh(vec4, 5'b11111);
    `checkh(packed_elems[2], 16'h22);
    `checkh(packed_elems[0], 16'h11);
    `checkh(XZ, 4'bxz01);
    `checkh(XZ_KEY, 4'bzxxx);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
