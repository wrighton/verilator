// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A failed randomize() leaves the members of the objects of a dynamic array, queue or
// associative array of rand handles as they were, as those of a fixed-size array, also of
// arrays of such arrays (IEEE 1800-2023 18.6.3)

class Leaf;
  rand bit [7:0] x;
endclass

class Elem;
  rand bit [7:0] w;
  rand Leaf e;
  function new();
    e = new;
  endfunction
endclass

class DerivedElem extends Elem;
  rand bit [7:0] z;
endclass

class Sub;
  rand bit [7:0] y;
endclass

// Its constraints read a member of a member object, so its objects are randomized before its
// solve, which fails
class Owner;
  rand Sub m;
  rand Elem q[$];
  rand Elem d[];
  rand Elem aa[int];
  rand Elem wa[*];
  rand Elem f[2];
  rand bit [3:0] k;
  constraint c {m.y < 8'd8;}
  constraint c_bad {
    k > 4'd9;
    k < 4'd4;
  }
  function new();
    DerivedElem de;
    m = new;
    de = new;
    q.push_back(de);
    q.push_back(null);
    d = new[2];
    d[0] = new;
    d[1] = de;  // Also in the queue
    aa[5] = new;
    aa[-3] = new;
    wa[7] = new;
    foreach (f[i]) f[i] = new;
    c_bad.constraint_mode(0);
  endfunction
endclass

class Cell;
  rand bit [7:0] w;
  constraint c_w {w < 8'd100;}
endclass

typedef Cell row_t[];

// Its constraints read the objects of arrays of arrays
class Grid;
  rand Cell df[][1];
  rand Cell qf[$][2];
  rand Cell dff[][2][1];
  rand Cell fd[3:2][];
  rand Cell rb[][2:1];
  rand Cell ra[$][1:3];
  rand row_t tr[2];
  rand Cell af[int][1];
  rand Cell fa[1:2][int];
  rand Cell fw[2][*];
  rand Cell dd[][];
  rand Cell qq[$][$];
  rand bit [3:0] k;
  constraint c {
    foreach (df[i, j]) df[i][j].w > 8'd10;
    foreach (qf[i, j]) qf[i][j].w > 8'd10;
    foreach (dff[i, j, n]) dff[i][j][n].w > 8'd10;
    foreach (rb[i, j]) rb[i][j].w > 8'd10;
    foreach (ra[i, j]) ra[i][j].w > 8'd10;
  }
  constraint c_bad {
    k > 4'd9;
    k < 4'd4;
  }
  // The values of all the objects
  function string values();
    string s = "";
    foreach (df[i, j]) s = {s, $sformatf(" %0d", df[i][j].w)};
    foreach (qf[i, j]) s = {s, $sformatf(" %0d", qf[i][j].w)};
    foreach (dff[i, j, n]) s = {s, $sformatf(" %0d", dff[i][j][n].w)};
    foreach (fd[i, j]) s = {s, $sformatf(" %0d", fd[i][j].w)};
    foreach (rb[i, j]) s = {s, $sformatf(" %0d", rb[i][j].w)};
    foreach (ra[i, j]) s = {s, $sformatf(" %0d", ra[i][j].w)};
    foreach (tr[i, j]) s = {s, $sformatf(" %0d", tr[i][j].w)};
    s = {s, $sformatf(" %0d", af[-4][0].w)};
    foreach (fa[i]) s = {s, $sformatf(" %0d", fa[i][7].w)};
    foreach (fw[i]) s = {s, $sformatf(" %0d", fw[i]["x"].w)};
    s = {s, $sformatf(" %0d %0d", dd[0][0].w, qq[0][0].w)};
    return s;
  endfunction
  function new();
    df = new[2];
    foreach (df[i, j]) df[i][j] = new;
    qf = '{'{null, null}};
    foreach (qf[i, j]) qf[i][j] = new;
    dff = new[1];
    foreach (dff[i, j, n]) dff[i][j][n] = new;
    foreach (fd[i]) fd[i] = new[1];
    foreach (fd[i, j]) fd[i][j] = new;
    rb = new[1];
    foreach (rb[i, j]) rb[i][j] = new;
    ra = '{'{null, null, null}};
    foreach (ra[i, j]) ra[i][j] = new;
    foreach (tr[i]) tr[i] = new[1];
    foreach (tr[i, j]) tr[i][j] = new;
    af[-4][0] = new;
    foreach (fa[i]) fa[i][7] = new;
    foreach (fw[i]) fw[i]["x"] = new;
    dd = new[1];
    dd[0] = new[1];
    dd[0][0] = new;
    qq.push_back('{null});
    qq[0][0] = new;
  endfunction
endclass

// An object of a dynamic array of handles whose own randomize(), in the basic randomization,
// fails after its other members are randomized
class Item;
  rand bit [7:0] x;
  bit bad;
  constraint c {bad -> (x > 8'd10 && x < 8'd5);}
endclass

class Wrap;
  rand bit [7:0] v;
  rand Item c;
  function new();
    c = new;
  endfunction
endclass

class Later;
  rand Wrap a1;
  rand Item arr[];
  rand bit [7:0] u;
  randc bit [1:0] rc;
  rand bit [7:0] s;
  function new();
    a1 = new;
    arr = new[2];
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Owner o = new;
    automatic Later l = new;
    DerivedElem de;
    int randomize_result;
    bit [7:0] v0, u0, s0, x0;
    bit [1:0] rc0;

    $cast(de, o.q[0]);
    de.w = 8'd7;
    de.e.x = 8'd44;
    de.z = 8'd45;
    o.d[0].w = 8'd8;
    o.aa[-3].e.x = 8'd46;
    o.wa[7].w = 8'd48;
    o.f[1].e.x = 8'd47;
    o.m.y = 8'd3;
    o.c_bad.constraint_mode(1);
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);
    `checkd(de.w, 7);
    `checkd(de.e.x, 44);
    `checkd(de.z, 45);
    `checkd(o.q[1] == null, 1);
    `checkd(o.d[0].w, 8);
    `checkd(o.aa[-3].e.x, 46);
    `checkd(o.wa[7].w, 48);
    `checkd(o.f[1].e.x, 47);
    `checkd(o.m.y, 3);
    o.c_bad.constraint_mode(0);
    randomize_result = o.randomize();
    `checkd(randomize_result, 1);
    `checkd(o.m.y < 8, 1);
    `checkd(de.w != 7 || de.e.x != 44 || de.z != 45, 1);

    begin
      automatic Grid g = new;
      repeat (8) begin
        foreach (g.df[i, j]) g.df[i][j].w = 8'd50;
        foreach (g.qf[i, j]) g.qf[i][j].w = 8'd51;
        foreach (g.dff[i, j, n]) g.dff[i][j][n].w = 8'd52;
        foreach (g.fd[i, j]) g.fd[i][j].w = 8'd53;
        foreach (g.rb[i, j]) g.rb[i][j].w = 8'd54;
        foreach (g.ra[i, j]) g.ra[i][j].w = 8'd55;
        foreach (g.tr[i, j]) g.tr[i][j].w = 8'd56;
        g.af[-4][0].w = 8'd57;
        foreach (g.fa[i]) g.fa[i][7].w = 8'd58;
        foreach (g.fw[i]) g.fw[i]["x"].w = 8'd59;
        g.dd[0][0].w = 8'd60;
        g.qq[0][0].w = 8'd61;
        randomize_result = g.randomize();
        `checkd(randomize_result, 0);
        foreach (g.df[i, j]) `checkd(g.df[i][j].w, 50);
        foreach (g.qf[i, j]) `checkd(g.qf[i][j].w, 51);
        foreach (g.dff[i, j, n]) `checkd(g.dff[i][j][n].w, 52);
        foreach (g.fd[i, j]) `checkd(g.fd[i][j].w, 53);
        foreach (g.rb[i, j]) `checkd(g.rb[i][j].w, 54);
        foreach (g.ra[i, j]) `checkd(g.ra[i][j].w, 55);
        foreach (g.tr[i, j]) `checkd(g.tr[i][j].w, 56);
        `checkd(g.af[-4][0].w, 57);
        foreach (g.fa[i]) `checkd(g.fa[i][7].w, 58);
        foreach (g.fw[i]) `checkd(g.fw[i]["x"].w, 59);
        `checkd(g.dd[0][0].w, 60);
        `checkd(g.qq[0][0].w, 61);
      end
      g.c_bad.constraint_mode(0);
      randomize_result = g.randomize();
      `checkd(randomize_result, 1);
      foreach (g.df[i, j]) `checkd(g.df[i][j].w > 10 && g.df[i][j].w < 100, 1);
      foreach (g.qf[i, j]) `checkd(g.qf[i][j].w > 10 && g.qf[i][j].w < 100, 1);
      foreach (g.dff[i, j, n]) `checkd(g.dff[i][j][n].w > 10 && g.dff[i][j][n].w < 100, 1);
      foreach (g.fd[i, j]) `checkd(g.fd[i][j].w < 100, 1);
      foreach (g.rb[i, j]) `checkd(g.rb[i][j].w > 10 && g.rb[i][j].w < 100, 1);
      foreach (g.ra[i, j]) `checkd(g.ra[i][j].w > 10 && g.ra[i][j].w < 100, 1);
      foreach (g.tr[i, j]) `checkd(g.tr[i][j].w < 100, 1);
      `checkd(g.af[-4][0].w < 100, 1);
      foreach (g.fa[i]) `checkd(g.fa[i][7].w < 100, 1);
      foreach (g.fw[i]) `checkd(g.fw[i]["x"].w < 100, 1);
      `checkd(g.dd[0][0].w < 100, 1);
      `checkd(g.qq[0][0].w < 100, 1);
      // The objects the constraints do not read are randomized too
      begin
        automatic int moved = 0;
        repeat (4) begin
          randomize_result = g.randomize();
          `checkd(randomize_result, 1);
          if (g.fd[3][0].w != 53) moved |= 1;
          if (g.tr[0][0].w != 56) moved |= 2;
          if (g.af[-4][0].w != 57) moved |= 4;
          if (g.fa[1][7].w != 58) moved |= 8;
          if (g.fw[0]["x"].w != 59) moved |= 16;
          if (g.dd[0][0].w != 60) moved |= 32;
          if (g.qq[0][0].w != 61) moved |= 64;
        end
        `checkd(moved, 127);
      end
      // A failed call after a successful one keeps the values it gave
      begin
        automatic string kept = g.values();
        g.c_bad.constraint_mode(1);
        randomize_result = g.randomize();
        `checkd(randomize_result, 0);
        `checks(g.values(), kept);
      end
    end

    l.arr[1].bad = 1;
    repeat (8) begin
      v0 = l.a1.v;
      u0 = l.u;
      s0 = l.s;
      rc0 = l.rc;
      x0 = l.arr[0].x;
      randomize_result = l.randomize() with {s == 8'(v0 + 1);};
      `checkd(randomize_result, 0);
      `checkd(l.a1.v, v0);
      `checkd(l.u, u0);
      `checkd(l.s, s0);
      `checkd(l.rc, rc0);
      `checkd(l.arr[0].x, x0);
      randomize_result = l.randomize();
      `checkd(randomize_result, 0);
      `checkd(l.a1.v, v0);
      `checkd(l.u, u0);
      `checkd(l.arr[0].x, x0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
