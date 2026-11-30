// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of an array of base class handles that the containing object's constraints solve
// have the constraints of their own class: a derived class's constraint overrides the base's of
// the same name (IEEE 1800-2023 18.5.2), and its other constraints add to them

class Ov;
  rand bit [7:0] v;
  constraint c {v < 8'd50;}
endclass

class DOv extends Ov;
  constraint c {v > 8'd40;}
endclass

// With a variable the containing object's constraints do not read
class XOv extends Ov;
  rand bit [7:0] x;
  constraint c {
    v > 8'd40;
    x == v + 8'd1;
  }
endclass

class AOv extends Ov;
  constraint c_odd {v[0] == 1'b1;}
endclass

class Fixed;
  rand Ov arr[3];
  constraint h {foreach (arr[i]) arr[i].v > 8'd30;}
  function new(int derived);
    DOv d;
    foreach (arr[i]) begin
      if (i < derived) begin
        d = new;
        arr[i] = d;
      end else begin
        arr[i] = new;
      end
    end
  endfunction
endclass

class Added;
  rand Ov arr[2];
  constraint h {foreach (arr[i]) arr[i].v > 8'd30;}
  function new();
    AOv a;
    arr[0] = new;
    a = new;
    arr[1] = a;
  endfunction
endclass

// Two such arrays
class Two;
  rand Ov a[2];
  rand Ov b[];
  constraint h {
    foreach (a[i]) a[i].v > 8'd60;
    foreach (b[i]) b[i].v > 8'd60;
  }
  function new();
    DOv d;
    foreach (a[i]) begin
      d = new;
      a[i] = d;
    end
    b = new[2];
    foreach (b[i]) begin
      d = new;
      b[i] = d;
    end
  endfunction
endclass

// Only the overriding constraint allows the containing object's
class Dyn;
  rand Ov d[];
  constraint h {foreach (d[i]) d[i].v > 8'd60;}
  function new();
    DOv o;
    d = new[3];
    foreach (d[i]) begin
      o = new;
      d[i] = o;
    end
  endfunction
endclass

class Queue;
  rand Ov q[$];
  constraint h {foreach (q[i]) q[i].v > 8'd60;}
  function new();
    DOv o;
    repeat (3) begin
      o = new;
      q.push_back(o);
    end
  endfunction
endclass

class Extra;
  rand Ov d[];
  constraint h {foreach (d[i]) d[i].v > 8'd60;}
  function new();
    XOv o;
    d = new[2];
    foreach (d[i]) begin
      o = new;
      d[i] = o;
    end
  endfunction
endclass

// A null element, kept out by a guard
class Guarded;
  rand Ov arr[3];
  constraint h {foreach (arr[i]) if (arr[i] != null) arr[i].v > 8'd60;}
  function new();
    DOv o;
    foreach (arr[i]) begin
      o = new;
      arr[i] = o;
    end
    arr[1] = null;
  endfunction
endclass

// Guarded reads of a null, a base and a derived object
class GuardedBase;
  rand Ov arr[2];
  constraint h {foreach (arr[i]) if (arr[i] != null) arr[i].v > 8'd30;}
  function new();
    arr[0] = new;
  endfunction
endclass

class GuardedSingle;
  rand Ov h;
  constraint c_h {if (h != null) h.v > 8'd30;}
endclass

// Objects' rand member objects of a class with derived classes declaring constraints
class Init;
  rand bit [7:0] v;
  rand bit [7:0] w;
  constraint ci {w == v + 8'd1;}
endclass

class InitD extends Init;
  constraint ci {w == v + 8'd2;}
endclass

class Inst;
  rand Init init;
endclass

class Members;
  rand Inst inst[];
  rand bit [7:0] pv;
  constraint c {foreach (inst[i]) inst[i].init.v == pv + 8'(i);}
  constraint c_pv {pv < 8'd100;}
  function new();
    InitD d;
    inst = new[3];
    foreach (inst[i]) inst[i] = new;
    inst[0].init = new;
    foreach (inst[i]) begin
      if (i > 0) begin
        d = new;
        inst[i].init = d;
      end
    end
  endfunction
endclass

// Two levels down
class Wrap;
  rand Init init;
endclass

class Inst2;
  rand Wrap wr;
  function new();
    wr = new;
  endfunction
endclass

class Members2;
  rand Inst2 q[$];
  constraint c {foreach (q[i]) q[i].wr.init.v < 8'd100;}
  function new();
    Inst2 e;
    InitD d;
    repeat (2) begin
      e = new;
      q.push_back(e);
    end
    q[0].wr.init = new;
    d = new;
    q[1].wr.init = d;
  endfunction
endclass

// A null element, kept out by a guard, of a fixed-size array, and elements of the class
// itself and of a derived class overriding its constraint
class NullElemMembers;
  rand Inst inst[3];
  constraint c {foreach (inst[i]) if (inst[i] != null) inst[i].init.v == 8'(3 + i);}
  function new();
    InitD d;
    inst[1] = new;
    inst[2] = new;
    d = new;
    inst[1].init = d;
    inst[2].init = new;
  endfunction
endclass

class InitElems;
  rand Init arr[2];
  constraint c {foreach (arr[i]) arr[i].v == 8'(3 + i);}
  function new();
    InitD d;
    arr[0] = new;
    d = new;
    arr[1] = d;
  endfunction
endclass

// A null member object, kept out by a guard
class GuardedMembers;
  rand Inst inst[2];
  constraint c {foreach (inst[i]) if (inst[i].init != null) inst[i].init.v < 8'd100;}
  function new();
    InitD d;
    foreach (inst[i]) inst[i] = new;
    d = new;
    inst[0].init = d;
  endfunction
endclass

module t;
  initial begin
    automatic Fixed none = new(0);
    automatic Fixed one = new(1);
    automatic Fixed all = new(3);
    automatic Added added = new;
    automatic Dyn dyn = new;
    automatic Queue queue = new;
    automatic Guarded guarded = new;
    automatic Extra extra = new;
    automatic Two two = new;
    XOv xov;
    automatic Members members = new;
    automatic Members2 members2 = new;
    automatic GuardedMembers guardedMembers = new;
    automatic NullElemMembers nullElemMembers = new;
    automatic InitElems initElems = new;
    automatic GuardedBase guardedBase = new;
    automatic GuardedSingle guardedSingle = new;
    DOv dov;
    int randomize_result;

    repeat (20) begin
      randomize_result = none.randomize();
      `checkd(randomize_result, 1);
      foreach (none.arr[i]) `checkd(none.arr[i].v > 30 && none.arr[i].v < 50, 1'b1);
      randomize_result = one.randomize();
      `checkd(randomize_result, 1);
      `checkd(one.arr[0].v > 40, 1'b1);
      for (int i = 1; i < 3; ++i) `checkd(one.arr[i].v > 30 && one.arr[i].v < 50, 1'b1);
      randomize_result = all.randomize();
      `checkd(randomize_result, 1);
      foreach (all.arr[i]) `checkd(all.arr[i].v > 40, 1'b1);
      randomize_result = added.randomize();
      `checkd(randomize_result, 1);
      `checkd(added.arr[0].v > 30 && added.arr[0].v < 50, 1'b1);
      `checkd(added.arr[1].v > 30 && added.arr[1].v < 50 && added.arr[1].v[0], 1'b1);
      randomize_result = dyn.randomize();
      `checkd(randomize_result, 1);
      foreach (dyn.d[i]) `checkd(dyn.d[i].v > 60, 1'b1);
      randomize_result = queue.randomize();
      `checkd(randomize_result, 1);
      foreach (queue.q[i]) `checkd(queue.q[i].v > 60, 1'b1);
      randomize_result = two.randomize();
      `checkd(randomize_result, 1);
      foreach (two.a[i]) `checkd(two.a[i].v > 60, 1'b1);
      foreach (two.b[i]) `checkd(two.b[i].v > 60, 1'b1);
      randomize_result = extra.randomize();
      `checkd(randomize_result, 1);
      foreach (extra.d[i]) begin
        `checkd($cast(xov, extra.d[i]), 1);
        `checkd(xov.v > 60, 1'b1);
        `checkd(xov.x, xov.v + 8'd1);
      end
      randomize_result = guarded.randomize();
      `checkd(randomize_result, 1);
      `checkd(guarded.arr[0].v > 60 && guarded.arr[2].v > 60, 1'b1);
    end

    repeat (20) begin
      randomize_result = members.randomize();
      `checkd(randomize_result, 1);
      `checkd(members.inst[0].init.w, members.inst[0].init.v + 8'd1);
      for (int i = 1; i < 3; ++i) begin
        `checkd(members.inst[i].init.w, members.inst[i].init.v + 8'd2);
        `checkd(members.inst[i].init.v, members.pv + 8'(i));
      end
      randomize_result = members2.randomize();
      `checkd(randomize_result, 1);
      `checkd(members2.q[0].wr.init.w, members2.q[0].wr.init.v + 8'd1);
      `checkd(members2.q[1].wr.init.w, members2.q[1].wr.init.v + 8'd2);
      randomize_result = guardedMembers.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardedMembers.inst[0].init.w, guardedMembers.inst[0].init.v + 8'd2);
      randomize_result = nullElemMembers.randomize();
      `checkd(randomize_result, 1);
      `checkd(nullElemMembers.inst[1].init.v, 4);
      `checkd(nullElemMembers.inst[1].init.w, 6);
      `checkd(nullElemMembers.inst[2].init.v, 5);
      `checkd(nullElemMembers.inst[2].init.w, 6);
      randomize_result = initElems.randomize();
      `checkd(randomize_result, 1);
      `checkd(initElems.arr[0].w, 4);
      `checkd(initElems.arr[1].w, 6);
    end
    repeat (10) begin
      randomize_result = guardedBase.randomize();
      `checkd(randomize_result, 1);
      `checkd(guardedBase.arr[0].v > 30 && guardedBase.arr[0].v < 50, 1'b1);
    end
    randomize_result = guardedSingle.randomize();
    `checkd(randomize_result, 1);
    guardedSingle.h = new;
    randomize_result = guardedSingle.randomize();
    `checkd(randomize_result, 1);
    `checkd(guardedSingle.h.v > 30 && guardedSingle.h.v < 50, 1'b1);
    dov = new;
    guardedSingle.h = dov;
    randomize_result = guardedSingle.randomize();
    `checkd(randomize_result, 1);
    `checkd(dov.v > 40, 1'b1);
    // A member object's variable whose rand_mode is off keeps its value
    members.inst[1].init.w.rand_mode(0);
    members.inst[1].init.w = 8'd50;
    randomize_result = members.randomize();
    `checkd(randomize_result, 1);
    `checkd(members.inst[1].init.w, 50);
    `checkd(members.inst[1].init.v, 48);

    // A variable whose rand_mode is off keeps its value, which the solve reads
    dyn.d[1].v.rand_mode(0);
    dyn.d[1].v = 8'd99;
    randomize_result = dyn.randomize();
    `checkd(randomize_result, 1);
    `checkd(dyn.d[1].v, 99);
    dyn.d[1].v = 8'd45;
    randomize_result = dyn.randomize();
    `checkd(randomize_result, 0);
    `checkd(dyn.d[1].v, 45);
    dyn.d[1].v.rand_mode(1);
    // The array's rand_mode off: its objects are state, read by the holder
    foreach (dyn.d[i]) dyn.d[i].v = 8'd70;
    dyn.d.rand_mode(0);
    randomize_result = dyn.randomize();
    `checkd(randomize_result, 1);
    foreach (dyn.d[i]) `checkd(dyn.d[i].v, 70);
    dyn.d[0].v = 8'd45;
    randomize_result = dyn.randomize();
    `checkd(randomize_result, 0);
    `checkd(dyn.d[0].v, 45);
    dyn.d.rand_mode(1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
