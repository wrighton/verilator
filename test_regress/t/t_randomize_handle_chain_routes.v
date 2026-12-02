// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A class whose rand handle a constraint of another class reads through, so the handle is
// globally constrained, solves the constraints of the handle's object itself whenever its
// randomize() runs as a solve of its own: called on it, through a handle of a class it extends
// or implements, as the object of a rand handle or the element of a rand array or struct of
// another object, or merged by the object holding it (IEEE 1800-2023 18.5.2, 18.5.8)

class Leaf;
  rand bit [7:0] x;
  constraint c {x inside {[10:20]};}
endclass

// Randomized directly
class Mid1;
  rand Leaf l;
endclass
class Top1;
  rand Mid1 m;
  constraint r {m.l.x != 15;}
endclass

// Through a handle of its base class
class Base2;
endclass
class Mid2 extends Base2;
  rand Leaf l;
endclass
class Top2;
  rand Mid2 m;
  constraint r {m.l.x != 15;}
endclass

// Through a handle of an interface class it implements
interface class Iface3;
endclass
class Mid3 implements Iface3;
  rand Leaf l;
endclass
class Top3;
  rand Mid3 m;
  constraint r {m.l.x != 15;}
endclass

// As the object of a rand handle of another object
class Mid4;
  rand Leaf l;
endclass
class Top4;
  rand Mid4 m;
  constraint r {m.l.x != 15;}
endclass
class Holder4;
  rand Mid4 m;
endclass

// As an element of a rand array of another object
class Mid5;
  rand Leaf l;
endclass
class Top5;
  rand Mid5 m;
  constraint r {m.l.x != 15;}
endclass
class Holder5;
  rand Mid5 arr[2];
endclass

// As a member of a rand struct of another object
class Mid6;
  rand Leaf l;
endclass
class Top6;
  rand Mid6 m;
  constraint r {m.l.x != 15;}
endclass
typedef struct {rand Mid6 m;} mid6_s;
class Holder6;
  rand mid6_s s;
endclass

// Merged by the object holding it, as a class derived from the handle's declares constraints
class Mid7;
  rand Leaf l;
endclass
class Mid7Derived extends Mid7;
  constraint d {l.x != 12;}
endclass
class Holder7;
  rand Mid7 m;
  constraint h {m.l.x != 14;}
endclass

module t;
  function automatic Leaf newLeaf();
    newLeaf = new;
    newLeaf.x = 0;
  endfunction
  function automatic bit inRange(Leaf l);
    return l.x >= 10 && l.x <= 20;
  endfunction

  initial begin
    Mid1 m1;
    Base2 b2;
    Mid2 m2;
    Iface3 i3;
    Mid3 m3;
    Holder4 h4;
    Holder5 h5;
    Holder6 h6;
    Holder7 h7;
    Mid7Derived m7;
    Top1 t1;
    int res;
    m1 = new;
    m2 = new;
    b2 = m2;
    m3 = new;
    i3 = m3;
    h4 = new;
    h4.m = new;
    h5 = new;
    h5.arr[0] = new;
    h5.arr[1] = new;
    h6 = new;
    h6.s.m = new;
    h7 = new;
    m7 = new;
    h7.m = m7;
    t1 = new;
    t1.m = m1;
    repeat (8) begin
      m1.l = newLeaf();
      res = m1.randomize();
      `checkd(res, 1);
      `checkd(inRange(m1.l), 1'b1);
      m2.l = newLeaf();
      res = b2.randomize();
      `checkd(res, 1);
      `checkd(inRange(m2.l), 1'b1);
      m3.l = newLeaf();
      res = i3.randomize();
      `checkd(res, 1);
      `checkd(inRange(m3.l), 1'b1);
      h4.m.l = newLeaf();
      res = h4.randomize();
      `checkd(res, 1);
      `checkd(inRange(h4.m.l), 1'b1);
      h5.arr[0].l = newLeaf();
      h5.arr[1].l = newLeaf();
      res = h5.randomize();
      `checkd(res, 1);
      `checkd(inRange(h5.arr[0].l), 1'b1);
      `checkd(inRange(h5.arr[1].l), 1'b1);
      h6.s.m.l = newLeaf();
      res = h6.randomize();
      `checkd(res, 1);
      `checkd(inRange(h6.s.m.l), 1'b1);
      m7.l = newLeaf();
      res = h7.randomize();
      `checkd(res, 1);
      `checkd(inRange(m7.l), 1'b1);
      `checkd(m7.l.x != 12 && m7.l.x != 14, 1'b1);
      // The holder of the chain solves it too
      m1.l = newLeaf();
      res = t1.randomize();
      `checkd(res, 1);
      `checkd(inRange(m1.l), 1'b1);
      `checkd(m1.l.x != 15, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
