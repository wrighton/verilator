// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() called by a constructor (IEEE 1800-2023 18.6.1)
class Plain;
  rand bit [6:0] x;
  int bad;
  int failed;
  constraint c {x > 7'd100;}
  function new();
    repeat (20) begin
      if (randomize() != 1) ++failed;
      if (x <= 7'd100) ++bad;
    end
  endfunction
endclass

class StaticCons;
  rand bit [6:0] x;
  int bad;
  int failed;
  static constraint c {x > 7'd100;}
  function new();
    repeat (20) begin
      if (randomize() != 1) ++failed;
      if (x <= 7'd100) ++bad;
    end
  endfunction
endclass

class Base;
  rand bit [6:0] x;
  constraint c_base {x > 7'd50;}
endclass

class Derived extends Base;
  rand bit [4:0] y;
  int bad;
  int failed;
  constraint c_derived {y == x[4:0];}
  function new();
    super.new();
    repeat (20) begin
      if (randomize() != 1) ++failed;
      if (x <= 7'd50 || y != x[4:0]) ++bad;
    end
  endfunction
endclass

class WithModes;
  rand bit [6:0] x;
  rand bit [6:0] y;
  int bad;
  int failed;
  constraint c {x < 7'd10;}
  function new();
    y = 7'd77;
    y.rand_mode(0);
    c.constraint_mode(0);
    repeat (20) begin
      if (randomize() with {x > 7'd120;} != 1) ++failed;
      if (x <= 7'd120 || y != 7'd77) ++bad;
    end
  endfunction
endclass

// randomize() with a constraint of its own, solving also the constraints of the class
class WithOther;
  rand bit [6:0] x;
  rand bit [6:0] y;
  int bad;
  int failed;
  constraint c {x > 7'd100;}
  function new();
    repeat (20) begin
      if (randomize() with {y < 7'd5;} != 1) ++failed;
      if (x <= 7'd100 || y >= 7'd5) ++bad;
    end
  endfunction
endclass

// Associative arrays filled by the constructor before it calls randomize()
class AssocInt;
  rand bit [6:0] a[int];
  int bad;
  int failed;
  constraint c {foreach (a[i]) a[i] inside {[1 : 9]};}
  function new();
    a[2] = 0;
    a[7] = 0;
    if (randomize() != 1) ++failed;
    foreach (a[i]) if (!(a[i] inside {[1 : 9]})) ++bad;
  endfunction
endclass

class AssocStr;
  rand bit [6:0] a[string];
  int bad;
  int failed;
  constraint c {foreach (a[i]) a[i] inside {[1 : 9]};}
  function new();
    a["x"] = 0;
    a["y"] = 0;
    if (randomize() != 1) ++failed;
    foreach (a[i]) if (!(a[i] inside {[1 : 9]})) ++bad;
  endfunction
endclass

// Creating another object, whose constructor calls randomize() too, before randomize()
class MakesOther;
  rand bit [6:0] x;
  MakesOther other;
  int bad;
  int failed;
  constraint c {x > 7'd100;}
  function new(bit make);
    if (make) other = new(0);
    if (randomize() != 1) ++failed;
    if (x <= 7'd100) ++bad;
  endfunction
endclass

// randomize() of an object of a derived class, called by the constructor of its base class,
// solves the object's class (IEEE 1800-2023 8.20). The derived class then initializes its
// properties with an initializer, z to 0, after super.new() returns (8.7), and keeps what the
// base constructor wrote to the others, y
class VBase;
  rand bit [6:0] x;
  int r;
  constraint cb {x > 7'd50;}
  function new();
    r = randomize();
  endfunction
endclass

class VDerived extends VBase;
  rand bit [6:0] y;
  rand bit [6:0] z = 0;
  constraint cd {y == x; z == x;}
endclass

// randomize() called through a method filling an associative array, called by the constructor
class AssocMethod;
  rand bit [6:0] a[int];
  int r;
  constraint c {foreach (a[i]) a[i] inside {[1 : 9]};}
  function new();
    fill_and_randomize();
  endfunction
  function void fill_and_randomize();
    a[2] = 0;
    a[7] = 0;
    r = randomize();
  endfunction
endclass

// randomize() called by an initializer of a property, before new() runs its statements
class InitProp;
  rand bit [6:0] x;
  constraint c {x > 7'd100;}
  int r = randomize();
endclass

// The same statement fills an associative array, then calls randomize()
class FillThenRand;
  rand bit [6:0] a[int];
  int r;
  constraint c {foreach (a[i]) a[i] > 7'd110;}
  function int fill();
    a[5] = 0;
    a[6] = 0;
    return 0;
  endfunction
  function new();
    r = fill() + randomize();
  endfunction
endclass

// A parameterized base class whose constructor calls randomize(), of an object of a class
// extending a specialization of it
class PBase #(int W = 4);
  rand bit [W-1:0] x;
  int r;
  constraint c {x > 2;}
  function new();
    r = randomize();
  endfunction
endclass

class PDerived extends PBase #(8);
  rand bit [7:0] z;
  constraint cz {z == x;}
endclass

// Copies, and objects only another object's randomize() solves
class Copied;
  rand bit [6:0] x;
  constraint c {x > 7'd100;}
endclass

class Member;
  rand bit [6:0] m;
  constraint cm {m > 7'd10;}
endclass

class MemberD extends Member;
  constraint cmd {m < 7'd20;}
endclass

class Holder;
  rand Member h;
  constraint ch {h.m != 7'd15;}
  function new();
    MemberD md;
    md = new;
    h = md;
  endfunction
endclass

// An associative array filled after new(), then randomize() with 'with' through a handle of the
// base class: its first randomize() registers the elements it has then
class FillBase;
  rand bit [6:0] x;
  constraint cb {x > 7'd100;}
endclass

class FillDerived extends FillBase;
  rand bit [6:0] a[int];
  constraint cd {foreach (a[i]) a[i] inside {[1 : 9]};}
endclass

// The constructor of a base class randomizes, then that of the derived class adds an element:
// a later randomize() solves it
class SnapBase;
  rand bit [6:0] x;
  int first;
  constraint cb {x == 7'd55;}
  function new();
    first = randomize();
  endfunction
endclass

class SnapDerived extends SnapBase;
  rand bit [6:0] a[int];
  constraint cd {foreach (a[i]) a[i] == 7'd7;}
  function new();
    super.new();
    a[3] = 0;
  endfunction
endclass

// pre_randomize() adds the element again after it was deleted
class PreBase;
  rand bit [6:0] x;
  constraint cb {x == 7'd55;}
endclass

class PreDerived extends PreBase;
  rand bit [6:0] a[int];
  constraint cd {foreach (a[i]) a[i] == 7'd7;}
  function new();
    a[3] = 0;
  endfunction
  function void pre_randomize();
    super.pre_randomize();
    a[3] = 0;
  endfunction
endclass

// The constructor replaces an element of a rand handle array after randomizing: a later
// randomize() solves the element the array has then, not the replaced one
class Elem;
  rand bit [6:0] x;
endclass

class ReplaceBase;
  rand bit [6:0] y;
  constraint cb {y < 7'd50;}
endclass

class ReplaceDerived extends ReplaceBase;
  rand Elem a[1];
  Elem old;
  int first;
  constraint cd {foreach (a[i]) a[i].x == 7'd7;}
  function new();
    super.new();
    a[0] = new;
    first = randomize();
    old = a[0];
    old.x = 7'd13;
    a[0] = new;
  endfunction
endclass

// An initializer of a derived class randomizes, constraining a variable the class declares,
// after a super.new() with an argument
class InitArgBase;
  rand bit [30:0] x;
  int sz;
  function new(int s = 0);
    sz = s;
  endfunction
endclass

class InitArgDerived extends InitArgBase;
  rand bit [30:0] y;
  constraint cy {y == 31'd42;}
  int r = randomize();
  function new();
    super.new(3);
  endfunction
endclass

// A copy whose mode of a variable differs from its original's
class CopyModeBase;
  rand bit [30:0] x;
endclass

class CopyModeDerived extends CopyModeBase;
  rand bit [30:0] y;
  constraint cy {y == 31'd17;}
endclass

// pre_randomize() switching a variable off and sizing an array before the first solve
class PreState;
  rand bit [6:0] x = 7'd5;
  rand bit [6:0] d[];
  constraint c {foreach (d[i]) d[i] > 7'd50;}
  function void pre_randomize();
    x.rand_mode(0);
    d = new[3];
  endfunction
endclass

// A queue and a dynamic array filled by the constructor before it calls randomize()
class CtorQueue;
  rand bit [6:0] q[$];
  int r;
  constraint c {foreach (q[i]) q[i] > 7'd100;}
  function new();
    q.push_back(0);
    q.push_back(0);
    r = randomize();
  endfunction
endclass

class CtorDyn;
  rand bit [6:0] d[];
  int r;
  constraint c {foreach (d[i]) d[i] < 7'd10;}
  function new();
    d = new[2];
    d[0] = 7'd99;
    d[1] = 7'd99;
    r = randomize();
  endfunction
endclass

// A copy of an object that ran its setup, then solved only through a holder
class CopyHolder;
  rand Member h;
  constraint ch {h.m < 7'd20;}
endclass

module t;
  initial begin
    automatic Plain p = new;
    automatic StaticCons s = new;
    automatic Derived d = new;
    automatic WithModes w = new;
    automatic WithOther wo = new;
    automatic AssocInt ai = new;
    automatic AssocStr as = new;
    automatic MakesOther mo = new(1);
    automatic VDerived vd = new;
    automatic AssocMethod am = new;
    automatic InitProp ip = new;
    automatic FillThenRand ftr = new;
    automatic PDerived pd = new;
    automatic Copied c1 = new;
    automatic Copied c2;
    automatic Copied c3;
    automatic VDerived vd2;
    automatic Holder ho = new;
    automatic Copied c4 = new;
    automatic Copied c5 = new;
    automatic FillDerived fd = new;
    automatic FillBase fb;
    int randomize_result;
    automatic SnapDerived sd = new;
    automatic SnapBase sb = sd;
    automatic PreDerived pdv = new;
    automatic PreBase pb = pdv;
    automatic PreState ps = new;
    automatic InitArgDerived iad = new;
    automatic CopyModeDerived cmd = new;
    automatic CopyModeDerived cmc;
    automatic ReplaceDerived rd = new;
    automatic ReplaceBase rb = rd;
    automatic CtorQueue cq = new;
    automatic CtorDyn cdy = new;
    automatic Member mem = new;
    automatic Member mcopy;
    automatic CopyHolder ch = new;
    `checkd(p.failed, 0);
    `checkd(p.bad, 0);
    `checkd(s.failed, 0);
    `checkd(s.bad, 0);
    `checkd(d.failed, 0);
    `checkd(d.bad, 0);
    `checkd(w.failed, 0);
    `checkd(w.bad, 0);
    `checkd(wo.failed, 0);
    `checkd(wo.bad, 0);
    `checkd(ai.failed, 0);
    `checkd(ai.bad, 0);
    `checkd(ai.a.num(), 2);
    `checkd(as.failed, 0);
    `checkd(as.bad, 0);
    `checkd(as.a.num(), 2);
    `checkd(mo.failed, 0);
    `checkd(mo.bad, 0);
    `checkd(mo.other.failed, 0);
    `checkd(mo.other.bad, 0);
    `checkd(vd.r, 1);
    `checkd(vd.x > 7'd50, 1);
    `checkd(vd.y, vd.x);
    `checkd(vd.z, 0);
    `checkd(am.r, 1);
    `checkd(am.a.num(), 2);
    foreach (am.a[i]) `checkd(am.a[i] inside {[1 : 9]}, 1);
    `checkd(ip.r, 1);
    `checkd(ip.x > 7'd100, 1);
    `checkd(ftr.r, 1);
    `checkd(ftr.a.num(), 2);
    foreach (ftr.a[i]) `checkd(ftr.a[i] > 7'd110, 1);
    `checkd(pd.r, 1);
    `checkd(pd.x > 2, 1);
    `checkd(pd.z, pd.x);
    // A copy of an object before its first randomize(), and after it
    c2 = new c1;
    randomize_result = c2.randomize();
    `checkd(randomize_result, 1);
    `checkd(c2.x > 7'd100, 1);
    `checkd(c1.x, 0);
    randomize_result = c1.randomize();
    `checkd(randomize_result, 1);
    c1.x = 7'd101;
    c3 = new c1;
    randomize_result = c3.randomize();
    `checkd(randomize_result, 1);
    `checkd(c3.x > 7'd100, 1);
    `checkd(c1.x, 7'd101);
    // Of an object that ran its setup in its base class's constructor
    vd2 = new vd;
    randomize_result = vd2.randomize();
    `checkd(randomize_result, 1);
    `checkd(vd2.x > 7'd50, 1);
    `checkd(vd2.y, vd2.x);
    // constraint_mode() and randomize(null) before the first randomize(), then a list of variables
    c4.c.constraint_mode(0);
    c4.x = 7'd5;
    randomize_result = c4.randomize(null);
    `checkd(randomize_result, 1);
    c4.c.constraint_mode(1);
    randomize_result = c4.randomize(null);
    `checkd(randomize_result, 0);
    randomize_result = c5.randomize(x);
    `checkd(randomize_result, 1);
    `checkd(c5.x > 7'd100, 1);
    fd.a[3] = 0;
    fd.a[8] = 0;
    fb = fd;
    randomize_result = fb.randomize() with {x < 7'd120;};
    `checkd(randomize_result, 1);
    `checkd(fd.x > 7'd100 && fd.x < 7'd120, 1);
    foreach (fd.a[i]) `checkd(fd.a[i] inside {[1 : 9]}, 1);
    `checkd(sd.first, 1);
    randomize_result = sb.randomize() with {x < 7'd100;};
    `checkd(randomize_result, 1);
    `checkd(sd.a[3], 7'd7);
    pdv.a.delete();
    randomize_result = pb.randomize() with {x < 7'd100;};
    `checkd(randomize_result, 1);
    `checkd(pdv.a[3], 7'd7);
    `checkd(rd.first, 1);
    randomize_result = rb.randomize() with {y < 7'd40;};
    `checkd(randomize_result, 1);
    `checkd(rd.a[0].x, 7'd7);
    `checkd(rd.old.x, 7'd13);
    `checkd(iad.r, 1);
    `checkd(iad.y, 31'd42);
    `checkd(iad.sz, 3);
    cmd.y.rand_mode(0);
    cmd.y = 31'd4;
    cmc = new cmd;
    cmc.y.rand_mode(1);
    cmc.y = 31'd1;
    randomize_result = cmc.randomize();
    `checkd(randomize_result, 1);
    `checkd(cmc.y, 31'd17);
    `checkd(cmd.y, 31'd4);
    `checkd(cmd.y.rand_mode(), 0);
    randomize_result = ps.randomize();
    `checkd(randomize_result, 1);
    `checkd(ps.x, 7'd5);
    `checkd(ps.d.size(), 3);
    foreach (ps.d[i]) `checkd(ps.d[i] > 7'd50, 1);
    `checkd(cq.r, 1);
    foreach (cq.q[i]) `checkd(cq.q[i] > 7'd100, 1);
    `checkd(cdy.r, 1);
    foreach (cdy.d[i]) `checkd(cdy.d[i] < 7'd10, 1);
    randomize_result = mem.randomize();
    `checkd(randomize_result, 1);
    mcopy = new mem;
    ch.h = mcopy;
    repeat (10) begin
      randomize_result = ch.randomize();
      `checkd(randomize_result, 1);
      `checkd(ch.h.m > 7'd10 && ch.h.m < 7'd20, 1);
    end
    // A member object only its holder's randomize() solves
    repeat (10) begin
      randomize_result = ho.randomize();
      `checkd(randomize_result, 1);
      `checkd(ho.h.m > 7'd10 && ho.h.m < 7'd20 && ho.h.m != 7'd15, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
