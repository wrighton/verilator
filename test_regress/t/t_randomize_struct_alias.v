// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object held only by members of rand structs, reached through two of them by one
// randomize() call: randomized, and its callbacks called, once, as through any two handles,
// whether the struct is a member of the object randomized, an element of an array, a member of
// another struct, or a member of a derived class only (IEEE 1800-2023 18.6.2)

class Leaf;
  rand bit [7:0] v;
  int pre;
  int post;
  constraint c {v < 8'd100;}
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

typedef struct {
  rand Leaf a;
  rand Leaf b;
} pair_t;

typedef struct {
  rand pair_t p;
  rand bit [3:0] k;
} outer_t;

class Direct;
  rand pair_t s;
endclass

class InArray;
  rand pair_t arr[2];
endclass

class Nested;
  rand outer_t s;
endclass

class Base;
  rand bit [3:0] q;
endclass

class Derived extends Base;
  rand pair_t s;
endclass

module t;
  initial begin
    automatic Leaf l = new;
    automatic Direct d = new;
    automatic InArray a = new;
    automatic Nested n = new;
    automatic Derived dv = new;
    automatic Base bh = dv;
    int res;
    d.s.a = l;
    d.s.b = l;
    res = d.randomize();
    `checkd(res, 1);
    `checkd(l.pre, 1);
    `checkd(l.post, 1);
    a.arr[0].a = l;
    a.arr[1].b = l;
    res = a.randomize();
    `checkd(res, 1);
    `checkd(l.pre, 2);
    `checkd(l.post, 2);
    n.s.p.a = l;
    n.s.p.b = l;
    res = n.randomize();
    `checkd(res, 1);
    `checkd(l.pre, 3);
    `checkd(l.post, 3);
    dv.s.a = l;
    dv.s.b = l;
    res = dv.randomize();
    `checkd(res, 1);
    `checkd(l.pre, 4);
    `checkd(l.post, 4);
    res = bh.randomize();
    `checkd(res, 1);
    `checkd(l.pre, 5);
    `checkd(l.post, 5);
    `checkd(l.v < 100, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
