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
// randomize(), or by those and one a class's own solve solves, is solved once with both
// (IEEE 1800-2023 18.4)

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

// An object shared with one a class's own solve solves, as its constraints read it, is solved
// in that solve, once with all the constraints on it
class OwnMid;
  rand Leaf l;
  rand bit [7:0] v;
  randc bit [1:0] w;
  bit [7:0] lim;
  constraint k {v == l.x; l.x >= lim; w < 2'd3;}
  function new(Leaf s);
    l = s;
  endfunction
endclass

class OwnTop;
  rand OwnMid m1, m2;
  rand bit [3:0] q;
  bit on = 1;
  constraint c {on -> m1.l.x < 8'd10;}
  function new(Leaf s1, Leaf s2);
    m1 = new(s1);
    m2 = new(s2);
  endfunction
endclass

class OwnPair;
  rand OwnMid a, b;
  function new(Leaf s1, Leaf s2);
    a = new(s1);
    b = new(s2);
  endfunction
endclass

class OwnOuter;
  rand OwnMid m;
  rand OwnPair p;
  constraint c {m.l.x < 8'd10;}
  function new(Leaf s, Leaf t);
    m = new(s);
    p = new(t, s);
  endfunction
endclass

// One object of two rand handles of a class, both read by its constraints, is randomized once a
// call, so its randc member goes through each value once a cycle
class TwoRead;
  rand Leaf o, h;
  rand bit [7:0] p;
  constraint c {
    p == o.x;
    h.x < 8'd200;
  }
  function new(Leaf s);
    o = s;
    h = s;
  endfunction
endclass

// A rand handle of an interface class passed to a constraint function, so solved with its holder
interface class Ided;
  pure virtual function int id();
endclass

class IdedImpl implements Ided;
  rand bit [3:0] x;
  virtual function int id();
    return 7;
  endfunction
endclass

class IdedHolder;
  rand Ided h;
  rand int p;
  function automatic int fromHandle(Ided arg);
    return arg.id();
  endfunction
  constraint c {p == fromHandle(h);}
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

    // Its randc variables, and those of the shared object, stepping once per call
    begin
      automatic Leaf s = new;
      automatic OwnTop ownTop = new(s, s);
      automatic bit [3:0] rcs = '0;
      automatic bit [3:0] ws = '0;
      for (int i = 0; i < 12; ++i) begin
        result = ownTop.randomize();
        `checkd(result, 1);
        `checkd(s.x < 8'd10, 1'b1);
        `checkd(ownTop.m1.v, s.x);
        `checkd(ownTop.m2.v, s.x);
        `checkd(s.pres, i + 1);
        `checkd(rcs[s.rc], 1'b0);
        rcs[s.rc] = 1'b1;
        `checkd(ws[ownTop.m2.w], 1'b0);
        ws[ownTop.m2.w] = 1'b1;
        if (i % 4 == 3) rcs = '0;
        if (i % 3 == 2) ws = '0;
      end
      result = ownTop.randomize() with {q < 4'd3;};
      `checkd(result, 1);
      `checkd(ownTop.q < 4'd3, 1'b1);
      `checkd(s.x < 8'd10, 1'b1);
      `checkd(ownTop.m1.v, s.x);
      `checkd(ownTop.m2.v, s.x);
    end

    // A failed call changes nothing, and the next one solves the objects again
    begin
      automatic Leaf s = new;
      automatic OwnTop ownTop = new(s, s);
      automatic bit [7:0] x;
      automatic bit [7:0] v1;
      automatic bit [7:0] v2;
      result = ownTop.randomize();
      `checkd(result, 1);
      x = s.x;
      v1 = ownTop.m1.v;
      v2 = ownTop.m2.v;
      ownTop.m2.lim = 8'd200;
      result = ownTop.randomize();
      `checkd(result, 0);
      `checkd(s.x, x);
      `checkd(ownTop.m1.v, v1);
      `checkd(ownTop.m2.v, v2);
      ownTop.m2.lim = 8'd4;
      repeat (4) begin
        result = ownTop.randomize();
        `checkd(result, 1);
        `checkd(s.x >= 8'd4 && s.x < 8'd10, 1'b1);
        `checkd(ownTop.m1.v, s.x);
        `checkd(ownTop.m2.v, s.x);
      end
    end

    // Shared no more, without the constraint reading it, along both handles, and null
    begin
      automatic Leaf s = new;
      automatic Leaf t = new;
      automatic OwnTop ownTop = new(s, t);
      repeat (4) begin
        result = ownTop.randomize();
        `checkd(result, 1);
        `checkd(s.x < 8'd10, 1'b1);
        `checkd(ownTop.m1.v, s.x);
        `checkd(ownTop.m2.v, t.x);
      end
      ownTop.on = 0;
      ownTop.m2.l = s;
      repeat (4) begin
        result = ownTop.randomize();
        `checkd(result, 1);
        `checkd(ownTop.m1.v, s.x);
        `checkd(ownTop.m2.v, s.x);
      end
      ownTop.on = 1;
      ownTop.m2 = ownTop.m1;
      repeat (4) begin
        result = ownTop.randomize();
        `checkd(result, 1);
        `checkd(s.x < 8'd10, 1'b1);
        `checkd(ownTop.m1.v, s.x);
      end
      ownTop.m2 = null;
      result = ownTop.randomize();
      `checkd(result, 1);
      `checkd(s.x < 8'd10, 1'b1);
      `checkd(ownTop.m1.v, s.x);
    end

    // Shared through an object of a class with no constraints of its own
    begin
      automatic Leaf s = new;
      automatic Leaf t = new;
      automatic OwnOuter ownOuter = new(s, t);
      repeat (8) begin
        result = ownOuter.randomize();
        `checkd(result, 1);
        `checkd(s.x < 8'd10, 1'b1);
        `checkd(ownOuter.m.v, s.x);
        `checkd(ownOuter.p.a.v, t.x);
        `checkd(ownOuter.p.b.v, s.x);
      end
    end

    begin
      automatic Leaf twoShared = new;
      automatic TwoRead two = new(twoShared);
      for (int cycle = 0; cycle < 16; ++cycle) begin
        seen = '0;
        repeat (4) begin
          result = two.randomize();
          `checkd(result, 1);
          `checkd(two.p, twoShared.x);
          `checkd(twoShared.x < 8'd200, 1'b1);
          `checkd(seen[twoShared.rc], 1'b0);
          seen[twoShared.rc] = 1'b1;
        end
      end
    end

    begin
      automatic IdedHolder ided = new;
      automatic IdedImpl idedImpl = new;
      ided.h = idedImpl;
      result = ided.randomize();
      `checkd(result, 1);
      `checkd(ided.p, 7);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
