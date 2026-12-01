// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Elements of unpacked-array members of an unpacked struct forced, alone and with forces of the
// struct or of the member, and members of a nested struct forced

module t;
  typedef struct {
    logic [7:0] x;
    logic [7:0] y;
  } in_t;
  typedef struct {
    logic [7:0] a;
    logic [7:0] arr[3];
    logic [7:0] m[2][2];
    in_t sa[2];
  } st_t;

  typedef struct {
    logic [7:0] a;
    logic [7:0] b;
  } ab_t;
  typedef struct {
    ab_t inner;
    logic [7:0] t;
  } nest_t;

  st_t s;
  st_t fs;
  st_t copy;
  logic [7:0] f2;
  logic [7:0] fm;
  logic [7:0] fa[3];
  in_t fi;
  logic [7:0] loc[3];
  nest_t n;
  nest_t tn;
  logic [7:0] nsrc;

  initial begin
    s.a = 8'h11;
    s.arr = '{8'h15, 8'h16, 8'h17};
    s.m = '{'{8'h40, 8'h41}, '{8'h42, 8'h43}};
    s.sa[0] = '{8'h50, 8'h51};
    s.sa[1] = '{8'h52, 8'h53};
    f2 = 8'h77;
    fm = 8'h99;
    fa = '{8'h25, 8'h26, 8'h27};
    fi = '{8'h60, 8'h61};
    fs = s;
    fs.a = 8'h21;
    fs.arr = '{8'h35, 8'h36, 8'h37};
    #1;
    force s.arr[2] = f2;
    force s.m[1][0] = fm;
    force s.sa[1].x = fi.x;
    #1;
    `checkh({s.a, s.arr[2], s.arr[1]}, 24'h117716);
    `checkh({s.m[1][0], s.m[1][1]}, 16'h9943);
    `checkh({s.sa[1].x, s.sa[1].y}, 16'h6053);
    loc = s.arr;
    `checkh(loc[2], 8'h77);
    copy = s;
    `checkh({copy.arr[2], copy.m[1][0], copy.sa[1].x}, 24'h779960);
    // The forced element follows its value
    f2 = 8'h78;
    #1;
    `checkh(s.arr[2], 8'h78);
    // Of forces of the struct, the member and the element, the latest applies
    force s = fs;
    #1;
    `checkh({s.arr[2], s.m[1][0]}, 16'h3742);
    force s.arr[2] = f2;
    #1;
    `checkh({s.arr[2], s.arr[1]}, 16'h7836);
    force s.arr = fa;
    #1;
    `checkh(s.arr[2], 8'h27);
    force s.arr[0] = f2;
    #1;
    `checkh({s.arr[0], s.arr[2]}, 16'h7827);
    release s.arr;
    #1;
    `checkh({s.arr[0], s.arr[2]}, 16'h3537);
    release s;
    #1;
    `checkh({s.arr[0], s.a}, 16'h3521);
    // Released, the element keeps its value until written
    force s.arr[1] = f2;
    #1;
    release s.arr[1];
    #1;
    `checkh(s.arr[1], 8'h78);
    s.arr[1] = 8'h01;
    #1;
    `checkh(s.arr[1], 8'h01);
    // A write of a forced member is not seen while it is forced
    force s.a = f2;
    #1;
    s.a = 8'h02;
    copy = s;
    `checkh({s.a, copy.a}, 16'h7878);
    release s.a;
    #1;
    `checkh(s.a, 8'h78);
    // A forced member of a nested struct, in direct and whole reads
    n.inner.a = 8'h31;
    n.inner.b = 8'h32;
    n.t = 8'h33;
    nsrc = 8'hd1;
    force n.inner.b = nsrc;
    #1;
    tn = n;
    `checkh({n.inner.b, tn.inner.a, tn.inner.b, tn.t}, 32'hd131d133);
    n.inner.b = 8'h77;
    nsrc = 8'hd2;
    #1;
    tn = n;
    `checkh({n.inner.b, tn.inner.b, tn.t}, 24'hd2d233);
    release n.inner.b;
    #1;
    `checkh(n.inner.b, 8'hd2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
