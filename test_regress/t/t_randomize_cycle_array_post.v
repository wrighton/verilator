// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of an array of rand class handles whose class is in a cycle of rand class
// handles, and the objects they hold around it, are randomized, and have their pre_randomize()
// and post_randomize() called once a successful call (IEEE 1800-2023 18.6.1), also where the
// constraints of the object randomized read their members, of a fixed-size, dynamic, queue or
// associative array, whether or not the constraints of a class read the members of the objects
// held, and only their pre_randomize() in a failed call; but those of an element or an array
// with rand_mode off, neither

typedef class Q;
typedef class QN;

class R;
  rand bit [7:0] x;
  constraint c_x {x < 8'd50;}
endclass

// Of objects whose members the constraints of one class read through the cycle
class P;
  rand Q q;
  rand bit [3:0] v;
  rand bit [7:0] a[2];
  rand R rs[2];
  int pres;
  function new();
    foreach (rs[i]) rs[i] = new;
  endfunction
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class Q;
  rand P p;
  rand bit [3:0] v;
  rand bit [7:0] w;
  int pres;
  int posts;
  constraint c_w {w < 8'd200;}
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

function automatic P newPair();
  P p = new;
  p.q = new;
  p.q.p = p;
  return p;
endfunction

// And of objects whose members no constraint reads through the cycle
class PN;
  rand QN q;
  rand bit [3:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class QN;
  rand PN p;
  rand bit [7:0] w;
  int pres;
  int posts;
  constraint c_w {w < 8'd200;}
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

function automatic PN newPairN();
  PN p = new;
  p.q = new;
  p.q.p = p;
  return p;
endfunction

// The array's objects' members read by the constraints, through one or two handles
class Holder;
  rand P arr[3];
  bit bad;
  constraint c {
    foreach (arr[i]) {
      arr[i].v != 4'd3;
      arr[i].q.v != 4'd5;
    }
    bad -> arr[0].v == 4'd1 && arr[0].v == 4'd2;
  }
  function new();
    foreach (arr[i]) arr[i] = newPair();
  endfunction
endclass

// And of objects whose members a constraint reads through the cycle, merged into its solve
typedef class QM;

class PM;
  rand QM q;
  rand bit [3:0] v;
endclass

class QM;
  rand PM p;
  rand bit [6:0] u;
  rand bit [6:0] w;
  int posts;
  constraint c_w {w < 7'd100;}
  function void post_randomize();
    ++posts;
  endfunction
endclass

function automatic PM newPairM();
  PM p = new;
  p.q = new;
  p.q.p = p;
  return p;
endfunction

class ReaderM;
  rand PM arr[string];
  constraint c {foreach (arr[i]) arr[i].q.u != 7'd5;}
  function new();
    arr["a"] = newPairM();
  endfunction
endclass

// Only through one, of associative arrays
class AssocHolderM;
  rand PM arr[int];
  constraint c {foreach (arr[i]) arr[i].v != 4'd3;}
  function new();
    arr[3] = newPairM();
    arr[-1] = newPairM();
  endfunction
endclass

class AssocHolder;
  rand PN arr[int];
  constraint c {foreach (arr[i]) arr[i].v != 4'd3;}
  function new();
    arr[3] = newPairN();
    arr[-1] = newPairN();
  endfunction
endclass

// Only through one, of dynamic and queue arrays
class DynHolder;
  rand P arr[];
  rand P que[$];
  constraint c {
    foreach (arr[i]) arr[i].v != 4'd3;
    foreach (que[i]) que[i].v != 4'd3;
  }
  function new();
    arr = new[2];
    foreach (arr[i]) arr[i] = newPair();
    repeat (2) que.push_back(newPair());
  endfunction
endclass

// None read
class Plain;
  rand PN arr[2];
  function new();
    foreach (arr[i]) arr[i] = newPairN();
  endfunction
endclass

module t;
  function automatic void clear(P p);
    p.pres = 0;
    p.posts = 0;
    p.q.pres = 0;
    p.q.posts = 0;
  endfunction
  function automatic void check(P p, int pres, int posts);
    `checkd(p.pres, pres);
    `checkd(p.posts, posts);
    `checkd(p.q.pres, pres);
    `checkd(p.q.posts, posts);
    if (posts != 0) `checkd(p.q.w < 8'd200, 1'b1);
    foreach (p.rs[i]) `checkd(p.rs[i].x < 8'd50, 1'b1);
  endfunction
  function automatic void clearN(PN p);
    p.pres = 0;
    p.posts = 0;
    p.q.pres = 0;
    p.q.posts = 0;
  endfunction
  function automatic void checkN(PN p, int pres, int posts);
    `checkd(p.pres, pres);
    `checkd(p.posts, posts);
    `checkd(p.q.pres, pres);
    `checkd(p.q.posts, posts);
    if (posts != 0) `checkd(p.q.w < 8'd200, 1'b1);
  endfunction

  initial begin
    Holder h;
    AssocHolder ah;
    AssocHolderM am;
    ReaderM rm;
    DynHolder d;
    Plain pl;
    int res;
    int moved;
    int movedv;
    int moveda;
    int movedx;
    int moveda2;
    int movedm;
    bit [7:0] w;
    bit [7:0] wa;
    bit [6:0] wm;
    bit [3:0] qv;
    bit [7:0] a;
    bit [7:0] x;
    h = new;
    ah = new;
    am = new;
    rm = new;
    d = new;
    pl = new;
    moved = 0;
    movedv = 0;
    moveda = 0;
    movedx = 0;
    moveda2 = 0;
    movedm = 0;
    repeat (10) begin
      w = h.arr[1].q.w;
      qv = d.arr[1].q.v;
      a = d.que[1].a[0];
      x = h.arr[1].rs[1].x;
      foreach (h.arr[i]) clear(h.arr[i]);
      res = h.randomize();
      `checkd(res, 1);
      foreach (h.arr[i]) begin
        check(h.arr[i], 1, 1);
        `checkd(h.arr[i].v != 4'd3 && h.arr[i].q.v != 4'd5, 1'b1);
      end
      wa = ah.arr[-1].q.w;
      foreach (ah.arr[i]) clearN(ah.arr[i]);
      res = ah.randomize();
      `checkd(res, 1);
      foreach (ah.arr[i]) checkN(ah.arr[i], 1, 1);
      if (ah.arr[-1].q.w != wa) ++moveda2;
      wm = am.arr[-1].q.w;
      foreach (am.arr[i]) am.arr[i].q.posts = 0;
      res = am.randomize();
      `checkd(res, 1);
      foreach (am.arr[i]) `checkd(am.arr[i].q.posts == 1 && am.arr[i].q.w < 7'd100, 1'b1);
      if (am.arr[-1].q.w != wm) ++movedm;
      res = rm.randomize();
      `checkd(res, 1);
      `checkd(rm.arr["a"].q.u != 7'd5 && rm.arr["a"].q.w < 7'd100, 1'b1);
      foreach (d.arr[i]) clear(d.arr[i]);
      foreach (d.que[i]) clear(d.que[i]);
      res = d.randomize();
      `checkd(res, 1);
      foreach (d.arr[i]) check(d.arr[i], 1, 1);
      foreach (d.que[i]) check(d.que[i], 1, 1);
      foreach (pl.arr[i]) clearN(pl.arr[i]);
      res = pl.randomize();
      `checkd(res, 1);
      foreach (pl.arr[i]) checkN(pl.arr[i], 1, 1);
      if (h.arr[1].q.w != w) ++moved;
      // Also a member no constraint reads of an object another class's constraints read
      if (d.arr[1].q.v != qv) ++movedv;
      if (d.que[1].a[0] != a) ++moveda;
      // And the objects of an array of handles of an object
      if (h.arr[1].rs[1].x != x) ++movedx;
    end
    `checkd(moved > 5, 1'b1);
    `checkd(movedv > 5, 1'b1);
    `checkd(moveda > 5, 1'b1);
    `checkd(movedx > 5, 1'b1);
    `checkd(moveda2 > 5, 1'b1);
    `checkd(movedm > 5, 1'b1);
    // A failed call
    h.bad = 1;
    foreach (h.arr[i]) clear(h.arr[i]);
    res = h.randomize();
    `checkd(res, 0);
    foreach (h.arr[i]) check(h.arr[i], 1, 0);
    h.bad = 0;
    // An element with rand_mode off
    h.arr[1].rand_mode(0);
    foreach (h.arr[i]) clear(h.arr[i]);
    res = h.randomize();
    `checkd(res, 1);
    check(h.arr[0], 1, 1);
    check(h.arr[1], 0, 0);
    check(h.arr[2], 1, 1);
    h.arr[1].rand_mode(1);
    // The array with rand_mode off
    d.arr.rand_mode(0);
    foreach (d.arr[i]) clear(d.arr[i]);
    foreach (d.que[i]) clear(d.que[i]);
    w = d.arr[0].q.w;
    res = d.randomize();
    `checkd(res, 1);
    foreach (d.arr[i]) check(d.arr[i], 0, 0);
    foreach (d.que[i]) check(d.que[i], 1, 1);
    `checkd(d.arr[0].q.w, w);
    // Break the cycles, so that their objects are freed and runtime leak checking stays clean
    foreach (h.arr[i]) h.arr[i].q.p = null;
    foreach (ah.arr[i]) ah.arr[i].q.p = null;
    foreach (am.arr[i]) am.arr[i].q.p = null;
    foreach (rm.arr[i]) rm.arr[i].q.p = null;
    foreach (d.arr[i]) d.arr[i].q.p = null;
    foreach (d.que[i]) d.que[i].q.p = null;
    foreach (pl.arr[i]) pl.arr[i].q.p = null;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
