// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object reached along two rand class handles, by objects randomized each by its own
// randomize(), is solved once with both (IEEE 1800-2023 18.4)

class Leaf;
  rand bit [7:0] x;
  randc bit [1:0] rc;
  int pres;
  function void pre_randomize;
    ++pres;
  endfunction
endclass

class Mid;
  rand Leaf l;
  rand bit [7:0] v;
  constraint k {v == l.x;}
  function new(Leaf s);
    l = s;
  endfunction
endclass

class Top;
  rand Mid m1, m2;
  function new(Leaf s1, Leaf s2);
    m1 = new(s1);
    m2 = new(s2);
  endfunction
endclass

class MidLow;
  rand Leaf l;
  constraint k {l.x < 8'd10;}
  function new(Leaf s);
    l = s;
  endfunction
endclass

class MidHigh;
  rand Leaf l;
  constraint k {l.x > 8'd20;}
  function new(Leaf s);
    l = s;
  endfunction
endclass

class Clash;
  rand MidLow low;
  rand MidHigh high;
  function new(Leaf s);
    low = new(s);
    high = new(s);
  endfunction
endclass

// The objects shared through objects of a class with no constraints of its own
class Pair;
  rand Mid a, b;
  function new(Leaf s);
    a = new(s);
    b = new(s);
  endfunction
endclass

class PairTop;
  rand Pair p;
  rand Mid m;
  function new(Leaf s);
    p = new(s);
    m = new(s);
  endfunction
endclass

// The objects shared by objects sharing objects
class MidBelow;
  rand Leaf l;
  rand bit [7:0] v;
  constraint k {
    v == l.x;
    l.x < 8'd50;
  }
  function new(Leaf s);
    l = s;
  endfunction
endclass

class MidAbove;
  rand Leaf l;
  rand bit [7:0] v;
  constraint k {
    v == l.x;
    l.x > 8'd20;
  }
  function new(Leaf s);
    l = s;
  endfunction
endclass

class Inner;
  rand MidBelow low;
  rand MidAbove high;
  rand bit [3:0] q;
  constraint c {q < 4'd9;}
  function new(Leaf s);
    low = new(s);
    high = new(s);
  endfunction
endclass

class Outer;
  rand Inner i1, i2;
  function new(Leaf s);
    i1 = new(s);
    i2 = new(s);
  endfunction
endclass

module t;
  initial begin
    automatic Leaf shared = new;
    automatic Top top = new(shared, shared);
    automatic Leaf other = new;
    automatic Leaf first = new;
    automatic Leaf second = new;
    automatic Top apart = new(first, second);
    automatic Clash clash = new(other);
    automatic bit [3:0] seen;
    automatic Leaf pairShared = new;
    automatic PairTop pairTop = new(pairShared);
    automatic Leaf outerShared = new;
    automatic Outer outer = new(outerShared);
    automatic int result;

    // Both constraints hold of the one object, randomized once per call, its randc variable
    // stepping once
    for (int cycle = 0; cycle < 3; ++cycle) begin
      seen = '0;
      repeat (4) begin
        result = top.randomize();
        `checkd(result, 1);
        `checkd(top.m1.v, shared.x);
        `checkd(top.m2.v, shared.x);
        `checkd(seen[shared.rc], 1'b0);
        seen[shared.rc] = 1'b1;
      end
    end
    `checkd(shared.pres, 12);

    for (int cycle = 0; cycle < 2; ++cycle) begin
      seen = '0;
      repeat (4) begin
        result = pairTop.randomize();
        `checkd(result, 1);
        `checkd(pairTop.p.a.v, pairShared.x);
        `checkd(pairTop.p.b.v, pairShared.x);
        `checkd(pairTop.m.v, pairShared.x);
        `checkd(seen[pairShared.rc], 1'b0);
        seen[pairShared.rc] = 1'b1;
      end
    end
    `checkd(pairShared.pres, 8);

    for (int cycle = 0; cycle < 2; ++cycle) begin
      seen = '0;
      repeat (4) begin
        result = outer.randomize();
        `checkd(result, 1);
        `checkd(outerShared.x > 8'd20 && outerShared.x < 8'd50, 1'b1);
        `checkd(outer.i1.low.v, outerShared.x);
        `checkd(outer.i1.high.v, outerShared.x);
        `checkd(outer.i2.low.v, outerShared.x);
        `checkd(outer.i2.high.v, outerShared.x);
        `checkd(seen[outerShared.rc], 1'b0);
        seen[outerShared.rc] = 1'b1;
      end
    end

    // Objects not shared are randomized each by its own randomize(), as before
    repeat (4) begin
      result = apart.randomize();
      `checkd(result, 1);
      `checkd(apart.m1.v, apart.m1.l.x);
      `checkd(apart.m2.v, apart.m2.l.x);
    end

    // Shared no more, then again, and through a null handle
    top.m2.l = first;
    repeat (2) begin
      result = top.randomize();
      `checkd(result, 1);
      `checkd(top.m1.v, shared.x);
      `checkd(top.m2.v, first.x);
    end
    top.m2.l = shared;
    top.m1 = null;
    result = top.randomize();
    `checkd(result, 1);
    `checkd(top.m2.v, shared.x);

    // Constraints of the two objects reading the shared one cannot hold together, so the call
    // fails and leaves it as it was (18.6.3)
    other.x = 8'd15;
    result = clash.randomize();
    `checkd(result, 0);
    `checkd(clash.low.l.x, 8'd15);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
