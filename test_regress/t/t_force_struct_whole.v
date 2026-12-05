// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  typedef struct {
    logic [3:0] a;
    logic [6:0] b;
  } pair_t;
  typedef struct {
    pair_t i;
    logic [4:0] c;
  } nest_t;
  typedef struct {
    logic [3:0] a;
    logic [1:0] arr[3];
    pair_t ps[2];
  } arr_t;

  // Force of a whole structure from another, then release
  pair_t fs;
  pair_t fu;
  initial begin
    fu.a = 4'h5;
    fu.b = 7'h2a;
    force fs = fu;
    #1;
    `checkh({fs.a, fs.b}, {4'h5, 7'h2a});
    fu.a = 4'h3;
    #1;
    `checkh({fs.a, fs.b}, {4'h3, 7'h2a});
    release fs;
    fu.a = 4'h9;
    #1;
    `checkh({fs.a, fs.b}, {4'h3, 7'h2a});
    fs.b = 7'h11;
    #1;
    `checkh({fs.a, fs.b}, {4'h3, 7'h11});
  end

  // Procedural continuous assignment of a whole structure, then deassign
  pair_t ps;
  pair_t pu;
  initial begin
    pu.a = 4'h6;
    pu.b = 7'h15;
    assign ps = pu;
    #1;
    `checkh({ps.a, ps.b}, {4'h6, 7'h15});
    pu.b = 7'h16;
    #1;
    `checkh({ps.a, ps.b}, {4'h6, 7'h16});
    deassign ps;
    ps.b = 7'h07;
    #1;
    `checkh({ps.a, ps.b}, {4'h6, 7'h07});
  end

  // Members forced one by one, read as a whole structure
  pair_t ms;
  pair_t mw;
  logic [3:0] ma;
  logic [6:0] mb;
  initial begin
    ma = 4'hc;
    mb = 7'h33;
    force ms.a = ma;
    force ms.b = mb;
    #1;
    mw = ms;
    `checkh({mw.a, mw.b}, {4'hc, 7'h33});
    `checkh({ms.a[1:0], ms.b[0], ms.a[3]}, {2'h0, 1'b1, 1'b1});
    release ms.a;
    release ms.b;
  end

  // Force of a whole structure from a bit-stream cast
  pair_t cs;
  logic [10:0] cv;
  initial begin
    cv = {4'h5, 7'h2a};
    force cs = pair_t'(cv);
    #1;
    `checkh({cs.a, cs.b}, {4'h5, 7'h2a});
    cv = {4'h3, 7'h1c};
    #1;
    `checkh({cs.a, cs.b}, {4'h3, 7'h1c});
    release cs;
  end

  // Structures with array members, read at runtime indices and as a whole
  arr_t as;
  arr_t au;
  arr_t aw;
  logic [1:0] at[3];
  logic [7:0] astream;
  initial begin
    au.a = 4'h7;
    au.arr = '{2'h1, 2'h2, 2'h3};
    au.ps[0] = '{a: 4'h4, b: 7'h05};
    au.ps[1] = '{a: 4'h6, b: 7'h07};
    force as = au;
    #1;
    for (int i = 0; i < 3; ++i) `checkh(as.arr[i], 2'(i + 1));
    for (int i = 0; i < 2; ++i) `checkh(as.ps[i].a, 4'(4 + 2 * i));
    aw = as;
    at = as.arr;
    `checkh({aw.a, aw.arr[0], aw.arr[1], aw.arr[2]}, {4'h7, 2'h1, 2'h2, 2'h3});
    `checkh({aw.ps[0].b, aw.ps[1].b, at[2]}, {7'h05, 7'h07, 2'h3});
    au.arr[1] = 2'h0;
    #1;
    `checkh(as.arr[1], 2'h0);
    release as;
    au.arr[1] = 2'h3;
    as.arr[0] = 2'h2;
    #1;
    `checkh({as.arr[0], as.arr[1], as.arr[2]}, {2'h2, 2'h0, 2'h3});
  end
  typedef struct {
    logic [3:0] a;
    logic [1:0] arr[2];
  } sarr_t;
  sarr_t sq;
  initial begin
    astream = 8'hb6;
    force sq = {>>{astream}};
    #1;
    `checkh({sq.a, sq.arr[0], sq.arr[1]}, {4'hb, 2'h1, 2'h2});
    release sq;
  end

  // Procedural continuous assignment of a structure with an array member from a bit-stream
  sarr_t ds;
  logic [7:0] dv;
  initial begin
    dv = 8'h5e;
    assign ds = {>>{dv}};
    #1;
    `checkh({ds.a, ds.arr[0], ds.arr[1]}, {4'h5, 2'h3, 2'h2});
    deassign ds;
    dv = 8'h00;
    #1;
    `checkh({ds.a, ds.arr[0], ds.arr[1]}, {4'h5, 2'h3, 2'h2});
    ds.arr[1] = 2'h1;
    #1;
    `checkh({ds.a, ds.arr[0], ds.arr[1]}, {4'h5, 2'h3, 2'h1});
  end

  // Packed structure members, and bit-stream sources
  typedef struct packed {
    logic [3:0] h;
    logic [3:0] l;
  } nib_t;
  typedef struct {
    logic [3:0] a;
    nib_t n;
  } pk_t;
  typedef struct {
    logic [3:0] a[2];
    logic [7:0] b;
  } ab_t;
  pk_t ks;
  pk_t ku;
  logic [11:0] kv;
  ab_t qs;
  logic [15:0] qv;
  initial begin
    ku.a = 4'h1;
    ku.n = 8'h23;
    force ks = ku;
    #1;
    `checkh({ks.a, ks.n}, {4'h1, 8'h23});
    ku.n.l = 4'h7;
    #1;
    `checkh({ks.a, ks.n.h, ks.n.l}, {4'h1, 4'h2, 4'h7});
    force ks.n = 8'hde;
    #1;
    `checkh({ks.a, ks.n}, {4'h1, 8'hde});
    release ks.n;
    #1;
    `checkh({ks.a, ks.n}, {4'h1, 8'h27});
    release ks;
    kv = 12'h456;
    force ks = {>>{kv}};
    #1;
    `checkh({ks.a, ks.n}, {4'h4, 8'h56});
    kv = 12'h89a;
    #1;
    `checkh({ks.a, ks.n}, {4'h8, 8'h9a});
    release ks;
    qv = 16'h5a3c;
    force qs = {>>{qv}};
    #1;
    `checkh({qs.a[0], qs.a[1], qs.b}, {4'h5, 4'ha, 8'h3c});
    qv = 16'h1234;
    #1;
    `checkh({qs.a[0], qs.a[1], qs.b}, {4'h1, 4'h2, 8'h34});
    release qs;
    assign qs = {>>{qv}};
    qv = 16'h5678;
    #1;
    `checkh({qs.a[0], qs.a[1], qs.b}, {4'h5, 4'h6, 8'h78});
    deassign qs;
  end

  // A member force within a structure force, and a structure force over a member force
  pair_t ls;
  pair_t lu;
  logic [3:0] la;
  initial begin
    lu.a = 4'h1;
    lu.b = 7'h02;
    la = 4'h3;
    force ls = lu;
    force ls.a = la;
    #1;
    `checkh({ls.a, ls.b}, {4'h3, 7'h02});
    release ls.a;
    #1;
    `checkh({ls.a, ls.b}, {4'h1, 7'h02});
    release ls;
    force ls.a = la;
    force ls = lu;
    #1;
    `checkh({ls.a, ls.b}, {4'h1, 7'h02});
    release ls.a;
    #1;
    `checkh({ls.a, ls.b}, {4'h1, 7'h02});
    release ls;
  end

  // Members and elements whose names or indices begin alike
  typedef struct {
    logic [3:0] a;
    logic [3:0] ab;
    logic [3:0] arr[12];
  } alike_t;
  alike_t es;
  alike_t eu;
  alike_t ew;
  initial begin
    es.a = 4'h1;
    es.ab = 4'h2;
    for (int i = 0; i < 12; ++i) es.arr[i] = 4'(i);
    force es.ab = 4'h9;
    force es.a = 4'h7;
    force es.arr[10] = 4'hc;
    force es.arr[1] = 4'hd;
    #1;
    `checkh({es.a, es.ab, es.arr[1], es.arr[10]}, {4'h7, 4'h9, 4'hd, 4'hc});
    ew = es;
    `checkh({ew.a, ew.ab, ew.arr[1], ew.arr[10], ew.arr[11]}, {4'h7, 4'h9, 4'hd, 4'hc, 4'hb});
    release es.a;
    release es.arr[1];
    #1;
    `checkh({es.a, es.ab, es.arr[1], es.arr[10]}, {4'h7, 4'h9, 4'hd, 4'hc});
    es.a = 4'h3;
    es.ab = 4'h4;
    #1;
    `checkh({es.a, es.ab}, {4'h3, 4'h9});
    release es.ab;
    release es.arr[10];
  end

  // Continuous reads of a structure with forced parts, and a wait on one
  typedef struct {
    logic [3:0] a;
    logic [3:0] arr[4];
  } cr_t;
  cr_t rs;
  cr_t ru;
  cr_t rw;
  logic [3:0] re;
  int ri = 2;
  logic rhit = 1'b0;
  assign rw = rs;
  assign re = rs.arr[ri];
  initial begin
    ru.a = 4'h1;
    ru.arr = '{4'h2, 4'h3, 4'h4, 4'h5};
    rs = '{4'h0, '{4'h0, 4'h0, 4'h0, 4'h0}};
    force rs.arr[2] = 4'hc;
    #1;
    `checkh({rw.a, rw.arr[1], rw.arr[2], re}, {4'h0, 4'h0, 4'hc, 4'hc});
    force rs = ru;
    #1;
    `checkh({rw.a, rw.arr[1], rw.arr[2], re}, {4'h1, 4'h3, 4'h4, 4'h4});
    fork
      begin
        wait (rs.arr[ri] == 4'h9);
        rhit = 1'b1;
      end
      begin
        #2;
        ru.arr[2] = 4'h9;
      end
    join
    `checkh(rhit, 1'b1);
    release rs;
  end

  // A bit range forced in a packed member, read with the member
  typedef struct {
    logic [3:0] a;
    logic [7:0] v;
  } br_t;
  br_t bs;
  br_t bu;
  logic [7:0] bv;
  initial begin
    bs.a = 4'h1;
    bs.v = 8'h34;
    force bs.v[7:4] = 4'ha;
    #1;
    bv = bs.v;
    `checkh({bs.v[7:4], bv, bs.v}, {4'ha, 8'ha4, 8'ha4});
    bu.a = 4'h2;
    bu.v = 8'h88;
    force bs = bu;
    force bs.v[3:0] = 4'h1;
    #1;
    `checkh({bs.a, bs.v}, {4'h2, 8'h81});
    release bs.v[3:0];
    #1;
    `checkh({bs.a, bs.v}, {4'h2, 8'h88});
    release bs;
  end

  // A forceable structure, forced as a whole, then written and read in the same process
  pair_t ws  /*verilator forceable*/;
  pair_t wk;
  logic [3:0] wx;
  pair_t wd;
  initial begin
    ws.a = 4'h1;
    ws.b = 7'h23;
    wk.a = 4'h9;
    wk.b = 7'h4a;
    #1;
    force ws = wk;
    #1;
    `checkh({ws.a, ws.b}, {4'h9, 7'h4a});
    release ws;
    #1;
    ws.a = 4'h3;
    ws.b = 7'h33;
    wx = ws.a;
    wd = ws;
    `checkh({wx, wd.a, wd.b}, {4'h3, 4'h3, 7'h33});
  end

  // Member forces of a forceable structure, written and read in the same process
  pair_t gs  /*verilator forceable*/;
  pair_t gk;
  pair_t gd;
  initial begin
    gs.a = 4'h1;
    gs.b = 7'h23;
    gk.a = 4'h9;
    gk.b = 7'h4a;
    #1;
    force gs = gk;
    #1;
    release gs;
    force gs.a = 4'hc;
    #1;
    gs.b = 7'h11;
    gd = gs;
    `checkh({gd.a, gd.b, gs.a}, {4'hc, 7'h11, 4'hc});
    release gs.a;
    #1;
    gs.a = 4'h3;
    gs.b = 7'h33;
    gd = gs;
    `checkh({gd.a, gd.b, gs.a, gs.b}, {4'h3, 7'h33, 4'h3, 7'h33});
    force gs.b = 7'h55;
    force gs = gk;
    #1;
    `checkh({gs.a, gs.b}, {4'h9, 7'h4a});
    force gs.b = 7'h66;
    #1;
    gd = gs;
    `checkh({gd.a, gd.b}, {4'h9, 7'h66});
    release gs.b;
    #1;
    `checkh({gs.a, gs.b}, {4'h9, 7'h4a});
    release gs;
  end

  // Overlapping bit ranges of packed parts, and packed union members
  typedef union packed {
    logic [7:0] w;
    struct packed {
      logic [3:0] h;
      logic [3:0] l;
    } p;
  } ou_t;
  typedef struct {
    logic [3:0] a;
    logic [14:0] v;
    ou_t u;
    logic [7:0] arr[3];
    logic [94:0] wide;
  } ov_t;
  ov_t os;
  logic [94:0] owsrc = 95'h1234_5678_9abc_def0_1234_5678;
  int oi = 1;
  initial begin
    os.a = 4'h1;
    os.v = 15'h1234;
    os.u = 8'h56;
    os.arr = '{8'h11, 8'h22, 8'h33};
    os.wide = '1;
    force os.v[7:4] = 4'h9;
    #1;
    `checkh({os.v, os.v[7:0], os.v[3:0]}, {15'h1294, 8'h94, 4'h4});
    force os.v[11:0] = 12'h777;
    #1;
    `checkh({os.v, os.v[7:4]}, {15'h1777, 4'h7});
    force os.v[5:2] = 4'h0;
    #1;
    `checkh(os.v, 15'h1743);
    release os.v[7:4];
    #1;
    `checkh(os.v, 15'h1743);
    release os.v;
    os.v[3:0] = 4'h0;
    #1;
    `checkh(os.v, 15'h1740);
    force os.u.p.h = 4'hf;
    #1;
    `checkh({os.u.w, os.u, os.u.p.l}, {8'hf6, 8'hf6, 4'h6});
    force os.u.w = 8'h12;
    #1;
    `checkh(os.u.p.h, 4'h1);
    force os.u.p.l = 4'he;
    #1;
    `checkh(os.u.w, 8'h1e);
    release os.u;
    #1;
    `checkh(os.u, 8'h1e);
    force os.arr[1][3:0] = 4'hc;
    force os.wide[70:30] = owsrc[70:30];
    #1;
    `checkh({os.arr[oi], os.arr[1]}, {8'h2c, 8'h2c});
    `checkh(os.wide, {24'hffffff, owsrc[70:30], 30'h3fffffff});
    owsrc = 95'h0;
    #1;
    `checkh(os.wide, {24'hffffff, 41'h0, 30'h3fffffff});
    force os = '{4'h5, 15'h0, 8'h0, '{8'h0, 8'h0, 8'h0}, 95'h0};
    #1;
    `checkh({os.v, os.arr[1], os.wide}, {15'h0, 8'h0, 95'h0});
    force os.v[3:0] = 4'h3;
    #1;
    `checkh(os.v, 15'h3);
    release os.v[3:0];
    #1;
    `checkh(os.v, 15'h0);
    release os;
    #1;
    `checkh({os.a, os.v}, {4'h5, 15'h0});
  end

  // Overlapping bit ranges of packed members with ascending and nonzero bounds
  typedef struct {
    // verilator lint_off ASCRANGE
    logic [1:9] r;
    // verilator lint_on ASCRANGE
    logic [12:5] n;
  } ob_t;
  ob_t ob;
  initial begin
    ob.r = 9'h1a5;
    ob.n = 8'h3c;
    force ob.r[2:5] = 4'h0;
    force ob.n[10:7] = 4'h5;
    #1;
    `checkh({ob.r, ob.n}, {9'h105, 8'h14});
    force ob.r[4:8] = 5'h1f;
    force ob.n[8:5] = 4'ha;
    #1;
    `checkh({ob.r, ob.n}, {9'h13f, 8'h1a});
    release ob.r[2:5];
    release ob.n[10:7];
    #1;
    `checkh({ob.r, ob.n}, {9'h13f, 8'h1a});
    ob.r = 9'h0;
    ob.n = 8'hff;
    #1;
    `checkh({ob.r, ob.n}, {9'h00e, 8'hfe});
  end

  // Bit ranges forced and released within a force of the whole packed member
  typedef struct {logic [11:0] m;} ow_t;
  ow_t ow;
  initial begin
    ow.m = 12'h123;
    force ow.m = 12'habc;
    #1;
    `checkh(ow.m, 12'habc);
    force ow.m[3:0] = 4'h5;
    #1;
    `checkh(ow.m, 12'hab5);
    release ow.m[11:8];
    #1;
    `checkh(ow.m, 12'hab5);
    ow.m = 12'h000;
    #1;
    `checkh(ow.m, 12'h0b5);
  end

  // Nested structures, as a whole and below a member
  nest_t ns;
  nest_t nu;
  nest_t nw;
  pair_t niw;
  initial begin
    nu.i.a = 4'h1;
    nu.i.b = 7'h02;
    nu.c = 5'h03;
    force ns = nu;
    #1;
    nw = ns;
    niw = ns.i;
    `checkh({nw.i.a, nw.i.b, nw.c}, {4'h1, 7'h02, 5'h03});
    `checkh({niw.a, niw.b}, {4'h1, 7'h02});
    nu.i.b = 7'h05;
    #1;
    `checkh({ns.i.a, ns.i.b, ns.c}, {4'h1, 7'h05, 5'h03});
    release ns;
    nu.i.b = 7'h07;
    #1;
    `checkh({ns.i.a, ns.i.b, ns.c}, {4'h1, 7'h05, 5'h03});
    ns.i.a = 4'h9;
    #1;
    `checkh({ns.i.a, ns.i.b, ns.c}, {4'h9, 7'h05, 5'h03});
    force ns.i = nu.i;
    #1;
    nw = ns;
    `checkh({nw.i.a, nw.i.b, nw.c}, {4'h1, 7'h07, 5'h03});
    release ns.i;
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
