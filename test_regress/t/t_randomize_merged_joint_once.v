// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object of a class merged into solves by its own class, whose basic randomization runs once
// per call, reached through two rand class handles of an object randomizing their objects each
// by its own randomize(), so solved in one solve with both (IEEE 1800-2023 18.4): its
// pre_randomize() and post_randomize() run once in a call that succeeds, and post_randomize()
// in none that fails (18.6.3), call after call. A pin of behaviour kept: it passes without the
// merges being made once per object too

class Leaf;
  rand bit [7:0] v;
  rand bit [7:0] w;  // Randomized by the basic randomization only
  bit fail;
  int pre;
  int post;
  constraint c {
    v < 8'd100;
    if (fail) {
      v == 1;
      v == 2;
    }
  }
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

// Its objects are merged by their own class, as a derived class declares constraints, and so are
// those of its rand class handles
class Base;
  rand Leaf l;
endclass

class Derived extends Base;
  constraint d {l.v > 8'd3;}
endclass

// Solves the object of its handle, as its constraint reads it
class Mid;
  rand Leaf l;
  rand bit [7:0] m;
  constraint k {m == l.v;}
endclass

// Randomizes its objects each by their own randomize(), as no constraint reads them
class Pair;
  rand Mid p;
  rand Mid q;
  rand bit [7:0] x;
endclass

module t;
  initial begin
    automatic Pair pair = new;
    automatic Leaf leaf = new;
    automatic Derived derived = new;
    int res;
    derived.l = new;
    res = derived.randomize();
    `checkd(res, 1);
    `checkd(derived.l.v > 8'd3 && derived.l.v < 8'd100, 1'b1);
    pair.p = new;
    pair.q = new;
    pair.p.l = leaf;
    pair.q.l = leaf;
    res = pair.randomize();
    `checkd(res, 1);
    `checkd(leaf.v < 8'd100, 1'b1);
    `checkd(pair.p.m, leaf.v);
    `checkd(pair.q.m, leaf.v);
    `checkd(leaf.pre, 1);
    `checkd(leaf.post, 1);
    // A call that fails runs no post_randomize(), and keeps the values
    leaf.fail = 1;
    leaf.v = 8'd33;
    leaf.w = 8'd44;
    res = pair.randomize();
    `checkd(res, 0);
    `checkd(leaf.v, 8'd33);
    `checkd(leaf.w, 8'd44);
    `checkd(leaf.pre, 2);
    `checkd(leaf.post, 1);
    // And the next call runs its callbacks once again
    leaf.fail = 0;
    res = pair.randomize();
    `checkd(res, 1);
    `checkd(leaf.v < 8'd100, 1'b1);
    `checkd(leaf.pre, 3);
    `checkd(leaf.post, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
