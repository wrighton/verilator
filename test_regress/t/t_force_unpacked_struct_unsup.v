// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces and releases of parts of elements of unpacked arrays of unpacked structures that are
// not forced apart from the rest of the element

class Cls;
  int v;
endclass

module t;
  typedef struct packed {
    logic [2:0] h;
    logic [4:0] l;
  } pk_t;
  typedef struct {
    logic [6:0] a;
    pk_t p;
    logic [64:0] c;
  } s_t;
  typedef struct {
    logic [6:0] a;
    string s;
  } str_t;
  typedef struct {
    logic [6:0] a;
    Cls h;
  } cls_t;

  s_t e[3:1];
  s_t d[2];
  wire s_t n[2];
  str_t ss[2];
  cls_t cs[2];
  logic [3:0] v4 = 4'h9;
  logic [4:0] v5 = 5'h1b;
  logic [6:0] v7 = 7'h55;

  assign n = d;

  initial begin
    force e[2].a[3:0] = v4;
    release e[2].a[3:0];
    force e[3].p.l = v5;
    force n[1].c[64:61] = v4;
    force ss[1].a = v7;
    release ss[1].a;
    force cs[0].a = v7;
  end
endmodule
