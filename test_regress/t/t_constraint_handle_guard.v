// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A rand class handle compared in a constraint guard is state; only the rand
// members of the object it refers to are solved (IEEE 1800-2023 18.5.12)
class Sub;
  rand int x;
endclass

class Holder;
  rand int y;
  rand Sub s;
  constraint c_y {y inside {[0 : 100]};}
  constraint c_member {if (s != null) s.x > y;}
endclass

class NullGuard;
  rand int y;
  rand Sub s;
  constraint c {
    (s == null) -> y == 9;
    (s != null) -> y == 5;
  }
endclass

class FuncArg;
  rand int y;
  rand Sub s;
  function int pick(Sub h);
    return h == null ? 9 : 5;
  endfunction
  constraint c {y == pick(s);}
endclass

// A handle a rand index selects depends on the index, so it is no state (see
// dependsOnRandValue), and the comparison does not take the index before the call
class RandIndex;
  Sub a[2];
  rand bit idx;
  rand int y;
  function int pick(Sub h);
    return h == null ? 5 : 19;
  endfunction
  constraint c {
    idx == 1;
    if (a[idx] != null) {y == 19;} else {y == 5;}
  }
endclass

class RandIndexArg extends RandIndex;
  constraint c {
    idx == 1;
    y == pick(a[idx]);
  }
endclass

// Handles of rand objects reached through what selects them by state are state too
class Outer;
  rand Sub h;
endclass

typedef struct {
  Sub h;
  rand int v;
} sub_holder_t;

class StateIndex;
  rand Sub a[2];
  int k;
  rand int y;
  constraint c {
    if (a[k] != null) {
      y == 19;
    } else {
      y == 5;
    }
  }
endclass

class MemberHandle;
  rand Outer o;
  rand int y;
  constraint c {
    if (o.h != null) {
      y == 19;
    } else {
      y == 5;
    }
  }
endclass

class StructHandle;
  rand sub_holder_t s;
  rand int y;
  constraint c {
    if (s.h != null) {
      y == 19;
    } else {
      y == 5;
    }
  }
endclass

module t;
  initial begin
    int res;

    begin
      automatic Holder h = new;
      h.s = new;
      repeat (10) begin
        res = h.randomize();
        `checkd(res, 1);
        `checkd(h.s.x > h.y, 1);
      end
    end

    begin
      automatic NullGuard g = new;
      res = g.randomize();
      `checkd(res, 1);
      `checkd(g.y, 9);
      g.s = new;
      res = g.randomize();
      `checkd(res, 1);
      `checkd(g.y, 5);
    end

    begin
      automatic FuncArg f = new;
      res = f.randomize();
      `checkd(res, 1);
      `checkd(f.y, 9);
      f.s = new;
      res = f.randomize();
      `checkd(res, 1);
      `checkd(f.y, 5);
    end

    begin
      automatic RandIndex r = new;
      automatic RandIndexArg ra = new;
      r.a[1] = new;
      res = r.randomize();
      if (res == 1) `checkd(r.y, 19);
      ra.a[1] = new;
      res = ra.randomize();
      if (res == 1) `checkd(ra.y, 19);
    end

    begin
      automatic StateIndex si = new;
      automatic MemberHandle mh = new;
      automatic StructHandle sh = new;
      si.a[1] = new;
      si.k = 1;
      res = si.randomize();
      `checkd(res, 1);
      `checkd(si.y, 19);
      si.k = 0;
      res = si.randomize();
      `checkd(res, 1);
      `checkd(si.y, 5);
      mh.o = new;
      mh.o.h = new;
      res = mh.randomize();
      `checkd(res, 1);
      `checkd(mh.y, 19);
      mh.o.h = null;
      res = mh.randomize();
      `checkd(res, 1);
      `checkd(mh.y, 5);
      sh.s.h = new;
      res = sh.randomize();
      `checkd(res, 1);
      `checkd(sh.y, 19);
      sh.s.h = null;
      res = sh.randomize();
      `checkd(res, 1);
      `checkd(sh.y, 5);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
