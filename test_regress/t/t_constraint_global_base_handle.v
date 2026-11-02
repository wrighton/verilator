// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Register model: a register randomized only through a base handle, and as a
// rand member of a block
class Obj;
endclass

class Field;
  rand bit [7:0] value;
  constraint c_value {value inside {[1 : 200]};}
endclass

class Reg extends Obj;
  rand Field f;
  function new;
    f = new;
  endfunction
endclass

class Block;
  rand Reg r;
  function new;
    r = new;
  endfunction
endclass

// Two base class handles, each three objects below the one whose constraint relates them
class Base;
  rand int unsigned x;
endclass
class Derived extends Base;
  constraint c_x {x inside {[100 : 900]};}
endclass
class Mid;
  rand Derived b;
  function new();
    b = new;
  endfunction
endclass
class Inner;
  rand Mid m;
  function new();
    m = new;
  endfunction
endclass
class Top;
  rand Inner lhs;
  rand Inner rhs;
  constraint c_sum {lhs.m.b.x > rhs.m.b.x + 300;}
  function new();
    lhs = new;
    rhs = new;
  endfunction
endclass
class Wrap;
endclass
class WrapD extends Wrap;
  rand Top top;
  function new();
    top = new;
  endfunction
endclass
class WrapDD extends WrapD;
endclass

// A class randomized through a base class handle, while a derived class is
// randomized directly
class BhPoint;
  rand bit [2:0] x;
endclass

class BhInner;
  rand BhPoint a;
  constraint c_fix {a.x == 3'd5;}
  function new();
    a = new;
  endfunction
endclass

class BhBase;
  rand int unsigned id;
endclass

class BhCfg extends BhBase;
  rand BhInner p;
  function new();
    p = new;
  endfunction
endclass

class BhCfgDerived extends BhCfg;
endclass

module t;

  // Randomized through 'wrap'; both values change
  task automatic run(Wrap wrap, WrapD nsame, int times);
    int ok;
    int lhs[int];
    int rhs[int];
    repeat (times) begin
      if (wrap != null) ok = wrap.randomize();
      else ok = nsame.randomize();
      `checkd(ok, 1);
      `checkd(nsame.top.lhs.m.b.x inside {[100 : 900]}, 1'b1);
      `checkd(nsame.top.rhs.m.b.x inside {[100 : 900]}, 1'b1);
      `checkd(nsame.top.lhs.m.b.x > nsame.top.rhs.m.b.x + 300, 1'b1);
      lhs[int'(nsame.top.lhs.m.b.x)] = 1;
      rhs[int'(nsame.top.rhs.m.b.x)] = 1;
    end
    `checkd(lhs.size() > times / 2, 1'b1);
    `checkd(rhs.size() > times / 2, 1'b1);
  endtask

  initial begin
    automatic Block blk = new;
    automatic Reg rg = new;
    automatic Obj o = rg;
    automatic BhCfg bc = new;
    automatic BhBase bb = bc;
    automatic BhCfgDerived bd = new;
    automatic WrapD wrap_d = new;
    automatic WrapDD wrap_dd = new;
    automatic int ok;
    automatic int changed = 0;
    automatic bit [7:0] prev;
    repeat (20) begin
      ok = blk.randomize();
      `checkd(ok, 1);
      `checkd(blk.r.f.value inside {[1 : 200]}, 1'b1);
      prev = rg.f.value;
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd(rg.f.value inside {[1 : 200]}, 1'b1);
      if (rg.f.value != prev) ++changed;
      ok = bd.randomize();
      `checkd(ok, 1);
      `checkd(bd.p.a.x, 5);
      ok = bb.randomize();
      `checkd(ok, 1);
      `checkd(bc.p.a.x, 5);
    end
    `checkd(changed > 10, 1'b1);
    run(wrap_d, wrap_d, 20);
    run(wrap_dd, wrap_dd, 20);
    run(null, wrap_d, 20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
