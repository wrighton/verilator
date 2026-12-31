// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Where the constraints of a class of a cycle of rand class handles read an object of the
// cycle, the objects reached around the cycle are solved in one solve with all their
// constraints (IEEE 1800-2023 18.5.8), whether randomized as the object holding the others, as
// an object some object's constraints read, of a rand class handle or of an array of them, or
// through a longer cycle, one through an object of a derived class, or one of objects of the
// same class; but not an object of a handle with rand_mode off

typedef class Q;

class P;
  rand Q q;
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

class Q;
  rand P p;
  rand bit [3:0] v;
  constraint c_v {v > p.v;}
endclass

function automatic P newPair();
  P p = new;
  p.q = new;
  p.q.p = p;
  return p;
endfunction

class Holder;
  rand P s;
  bit bad;
  constraint c {
    s.v < 4'd3;
    bad -> s.v == 4'd15;
  }
  function new();
    s = newPair();
  endfunction
endclass

class ArrHolder;
  rand P arr[3];
  constraint c {foreach (arr[i]) arr[i].v > 4'd8;}
  function new();
    foreach (arr[i]) arr[i] = newPair();
  endfunction
endclass

// Around a longer cycle
typedef class B;
typedef class C;

class A;
  rand B b;
  rand bit [3:0] v;
endclass

class B;
  rand C c;
endclass

class C;
  rand A a;
  rand bit [3:0] v;
  constraint c_v {v > a.v;}
endclass

class AHolder;
  rand A s;
  constraint c {s.v < 4'd3;}
  function new();
    s = new;
    s.b = new;
    s.b.c = new;
    s.b.c.a = s;
  endfunction
endclass

// Through an object of a derived class
typedef class PD;

class Base;
  rand bit [3:0] w;
endclass

class Der extends Base;
  rand PD p;
  constraint c_w {w > p.v;}
endclass

class PD;
  rand Base q;
  rand bit [3:0] v;
endclass

class DHolder;
  rand PD s;
  constraint c {s.v > 4'd8;}
  function new();
    Der d = new;
    s = new;
    d.p = s;
    s.q = d;
  endfunction
endclass

// Of objects of the same class, reached both ways
class Node;
  rand Node next;
  rand Node prev;
  rand bit [3:0] v;
  constraint c_v {next != null -> next.v > v;}
endclass

class NodeHolder;
  rand Node n;
  constraint c {n.v < 4'd3;}
  function new();
    Node m = new;
    n = new;
    m.next = n;
    n.prev = m;
  endfunction
endclass

module t;
  initial begin
    Holder h;
    ArrHolder ah;
    AHolder a;
    NodeHolder nh;
    DHolder dh;
    Der d;
    P p;
    P p2;
    P p3;
    int res;
    int moved;
    int p2_moved;
    int p3_moved;
    bit [3:0] v;
    h = new;
    ah = new;
    a = new;
    nh = new;
    dh = new;
    p = newPair();
    p2 = new;
    p3 = newPair();
    p3.q.p = new;
    moved = 0;
    p2_moved = 0;
    p3_moved = 0;
    repeat (20) begin
      v = h.s.v;
      h.s.pres = 0;
      h.s.posts = 0;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.s.v < 4'd3 && h.s.q.v > h.s.v, 1'b1);
      `checkd(h.s.pres, 1);
      `checkd(h.s.posts, 1);
      if (h.s.v != v) ++moved;
      res = ah.randomize();
      `checkd(res, 1);
      foreach (ah.arr[i]) `checkd(ah.arr[i].v > 4'd8 && ah.arr[i].q.v > ah.arr[i].v, 1'b1);
      res = a.randomize();
      `checkd(res, 1);
      `checkd(a.s.v < 4'd3 && a.s.b.c.v > a.s.v, 1'b1);
      res = dh.randomize();
      `checkd(res, 1);
      `checkd($cast(d, dh.s.q), 1);
      `checkd(dh.s.v > 4'd8 && d.w > dh.s.v, 1'b1);
      res = nh.randomize();
      `checkd(res, 1);
      `checkd(nh.n.v < 4'd3 && nh.n.prev.v < nh.n.v, 1'b1);
      // As the object randomized
      res = p.randomize();
      `checkd(res, 1);
      `checkd(p.q.v > p.v, 1'b1);
      res = p.q.randomize();
      `checkd(res, 1);
      `checkd(p.q.v > p.v, 1'b1);
      // As one whose 'v' no constraint reads, for lack of an object holding it
      v = p2.v;
      res = p2.randomize();
      `checkd(res, 1);
      if (p2.v != v) ++p2_moved;
      v = p3.v;
      res = p3.randomize();
      `checkd(res, 1);
      `checkd(p3.q.v > p3.q.p.v, 1'b1);
      if (p3.v != v) ++p3_moved;
    end
    `checkd(moved > 5, 1'b1);
    `checkd(p2_moved > 5, 1'b1);
    `checkd(p3_moved > 5, 1'b1);
    // A failed call changes none
    h.bad = 1;
    v = h.s.q.v;
    res = h.randomize();
    `checkd(res, 0);
    `checkd(h.s.q.v, v);
    h.bad = 0;
    // The object of a handle with rand_mode off is not randomized, nor are its constraints
    h.s.q.rand_mode(0);
    h.s.q.v = 4'd0;
    repeat (5) begin
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.s.q.v, 4'd0);
      `checkd(h.s.v < 4'd3, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
