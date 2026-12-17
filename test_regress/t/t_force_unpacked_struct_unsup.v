// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces of parts of elements of unpacked arrays that are not forced apart from the rest of the
// element

class Cls;
  int v;
endclass

module t;
  typedef struct {
    logic [6:0] a;
    string s;
  } str_t;
  typedef struct {
    logic [6:0] a;
    int q[$];
  } q_t;
  typedef struct {
    logic [6:0] a;
    string sa[2];
  } stra_t;
  typedef union {
    logic [63:0] w;
    logic [7:0] b;
  } u_t;
  typedef struct {
    logic [31:0] a;
    Cls h;
  } cls_t;
  typedef struct {
    logic [31:0] a;
    chandle h;
  } ch_t;

  str_t ss[2];
  q_t qs[2];
  stra_t sas[2];
  u_t us[3];
  wire u_t un[3];
  u_t ud[3];
  cls_t cs[3];
  ch_t chs[3];
  logic [3:0] v4 = 4'h9;
  logic [6:0] v7 = 7'h55;
  logic [7:0] v8 = 8'h5a;

  assign un = ud;

  initial begin
    force ss[1].a = v7;
    force qs[0].a = v7;
    force sas[0].a = v7;
    force us[1].w[7:4] = v4;
    force un[1].w[7:4] = v4;
    force cs[1].a[15:8] = v8;
    force chs[1].a[15:8] = v8;
  end
endmodule
