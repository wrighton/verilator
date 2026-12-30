// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef logic [6:0] elem_t;
  typedef elem_t [1:0] row_t;

  typedef struct packed {
    logic [2:0] pad;
    elem_t f;
  } packed_t;

  typedef struct {
    elem_t f;
    int k;
  } unpacked_t;

  typedef struct {
    elem_t m[2];
    elem_t n[2];
  } arrays_t;

  row_t [1:0] p2;
  elem_t u2[2][2];
  row_t up[2];
  arrays_t s;

  elem_t tab[4];
  logic [3:0][6:0] ptab;
  logic [31:0] w;
  packed_t ps;
  unpacked_t us;
  unpacked_t ua[2];
  logic [7:0] b;
  logic [15:0] wide[2][2];
  logic [1:0][1:0][15:0] pwide;
  logic [1:0] k;
  int i;

  // The default goes down to every element of the nested arrays
`define check_all(value, exp) \
  p2 = '{default: value}; \
  `checkh(p2, {4{exp}}); \
  u2 = '{default: value}; \
  foreach (u2[a, b]) `checkh(u2[a][b], exp); \
  up = '{default: value}; \
  foreach (up[a]) `checkh(up[a], {2{exp}}); \
  s = '{default: value}; \
  foreach (s.m[a]) `checkh(s.m[a], exp); \
  foreach (s.n[a]) `checkh(s.n[a], exp);

  // A stream is allowed, as if assigned to each element
`define check_stream(value, exp) \
  u2 = '{default: value}; \
  foreach (u2[a, b]) `checkh(u2[a][b], exp); \
  s = '{default: value}; \
  foreach (s.m[a]) `checkh(s.m[a], exp); \
  foreach (s.n[a]) `checkh(s.n[a], exp);

  // An expression has the width of the elements, as if assigned to each
`define check_wide(value, exp) \
  wide = '{default: value}; \
  foreach (wide[m, n]) `checkh(wide[m][n], exp); \
  pwide = '{default: value}; \
  `checkh(pwide, {4{exp}});

  initial begin
    i = 2;
    k = 2'd1;
    b = 8'h3d;
    foreach (tab[j]) tab[j] = 7'h51 + 7'(j);
    ptab = {7'h64, 7'h63, 7'h62, 7'h61};
    w = 32'h1234_5678;
    ps = '{pad: 3'd5, f: 7'h2d};
    us = '{f: 7'h4b, k: 3};
    ua[0] = '{f: 7'h35, k: 1};
    ua[1] = '{f: 7'h36, k: 2};

    // Indexes that are typed by replacing them
    `check_all(tab[int'(k)], 7'h52)
    `check_all(tab[(i + 1) % 3], 7'h51)
    `check_all(ptab[int'(k) + 1], 7'h63)
    // Others
    `check_all(tab[1], 7'h52)
    `check_all(tab[i], 7'h53)
    `check_all(ptab[i], 7'h63)
    `check_all(w[6:0], 7'h78)
    `check_all(w[4*i+:7], 7'h56)
    `check_all(ps.f, 7'h2d)
    `check_all(us.f, 7'h4b)
    `check_all(ua[i-1].f, 7'h36)
    `check_all(elem_t'(w), 7'h78)

    `check_stream({>>{tab[i]}}, 7'h53)
    `check_stream({<<{tab[i]}}, 7'h65)
    `check_stream({>>4{tab[int'(k)]}}, 7'h52)
    `check_stream({>>{us.f}}, 7'h4b)

    `check_wide(b ** 2, 16'h0e89)
    `check_wide(b ** 2 + 8'hf0, 16'h0f79)
    `check_wide(b + 8'hf0, 16'h012d)
    `check_wide(b * 8, 16'h01e8)
    `check_wide(-b, 16'hffc3)
    `check_wide(~b, 16'hffc2)

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
