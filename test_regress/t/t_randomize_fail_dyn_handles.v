// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A failed randomize() leaves the members of the objects of a dynamic array, queue or
// associative array of rand handles as they were, as those of a fixed-size array
// (IEEE 1800-2023 18.6.3)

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
