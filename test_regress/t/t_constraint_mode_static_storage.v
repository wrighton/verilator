// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The mode of a static constraint is that of the class declaring it, the same in all its
// objects (IEEE 1800-2023 18.5.10), and on until set off (18.9), also before any object exists

// Set and read before any object, through static methods
class Early;
  rand bit [6:0] x;
  static constraint c {x < 7'd10;}
  static function void set(bit on);
    c.constraint_mode(on);
  endfunction
  static function int get();
    return c.constraint_mode();
  endfunction
endclass

// Read only, never set
class ReadOnly;
  rand bit [6:0] x;
  static constraint c {x == 7'd3;}
  static function int get();
    return c.constraint_mode();
  endfunction
endclass

// A static constraint of a base class and one of a derived class
class Base;
  rand bit [6:0] x;
  static constraint sa {x > 7'd50;}
endclass

class Derived extends Base;
  static constraint sb {x[0] == 1'b1;}
endclass

// Sibling classes, each with its own
class Root;
  rand bit [6:0] x;
endclass

class Sib1 extends Root;
  static constraint s1 {x < 7'd10;}
endclass

class Sib2 extends Root;
  static constraint s2 {x > 7'd100;}
endclass

// A derived class's static constraint overriding its base class's
class Over extends Base;
  static constraint sa {x < 7'd20;}
endclass

// All the constraints of an object, its static ones too
class Mixed;
  rand bit [6:0] x;
  constraint n {x > 7'd0;}
  static constraint s {x < 7'd10;}
endclass

class StaticOnly;
  rand bit [6:0] x;
  static constraint s {x < 7'd10;}
endclass

// A static constraint overriding that of its base class, and a derived class adding one
class OvBase;
  rand bit [6:0] x;
  static constraint c {x < 7'd10;}
endclass

class OvChild extends OvBase;
  static constraint c {x > 7'd100;}
  static constraint d {x != 7'd101;}
endclass

class OvGrand extends OvChild;
  static constraint g {x != 7'd102;}
endclass

// Of an object through a handle of its base class, constraints not named elsewhere
class BhBase;
  rand bit [6:0] x;
endclass

class BhChild extends BhBase;
  constraint cc {x < 7'd10;}
  static constraint sc {x < 7'd20;}
endclass

// A non-static constraint replacing a static one of the base class
class NsBase;
  rand bit [6:0] x;
  static constraint k {x < 7'd10;}
endclass

class NsChild extends NsBase;
  constraint k {x > 7'd100;}
endclass

// The constraint of a rand member object, not of the object holding it
class Leaf;
  rand bit [6:0] x;
  constraint inner {x == 7'd5;}
endclass

class LeafHolderBase;
  rand bit [6:0] y;
endclass

class LeafHolder extends LeafHolderBase;
  rand Leaf leaf;
  constraint link {y == leaf.x;}
  function new();
    leaf = new;
  endfunction
endclass

// Randomized by its first constructor, before any mode was set
class InNew;
  rand bit [6:0] x;
  static constraint s {x == 7'd3;}
  int result;
  function new();
    result = randomize() with {x == 7'd4;};
  endfunction
endclass

// A static constraint of a rand member object, solved with its holder
class Held;
  rand bit [6:0] x;
  static constraint sh {x > 7'd50;}
endclass

class Holder;
  rand Held b;
  rand bit [6:0] y;
  constraint c_y {y == b.x;}
  function new();
    b = new;
  endfunction
endclass

module t;
  // Read where variables are initialized, before any object
  int early_mode = ReadOnly::get();
  int mode_calls = 0;
  int receiver_calls = 0;
  StaticOnly so_handle;

  function automatic bit next_mode();
    ++mode_calls;
    return mode_calls > 1;
  endfunction

  function automatic StaticOnly get_so();
    ++receiver_calls;
    return so_handle;
  endfunction

  initial begin
    automatic Early e1;
    automatic Early e2;
    automatic Derived d = new;
    automatic Base a = new;
    automatic Sib1 o1 = new;
    automatic Sib2 o2 = new;
    automatic Over ov = new;
    automatic Holder h = new;
    automatic Mixed m1 = new;
    automatic Mixed m2 = new;
    automatic StaticOnly so = new;
    automatic InNew in_new = new;
    automatic OvBase ob = new;
    automatic OvChild oc = new;
    automatic OvBase ob_oc = oc;
    automatic OvGrand og = new;
    automatic BhChild bc = new;
    automatic BhBase bb = bc;
    automatic NsBase nb = new;
    automatic NsChild nc = new;
    automatic LeafHolder lh = new;
    automatic LeafHolderBase lhb = lh;
    int n;
    int randomize_result;

    `checkd(early_mode, 1);
    `checkd(in_new.result, 0);
    `checkd(in_new.s.constraint_mode(), 1);
    `checkd(ReadOnly::get(), 1);
    `checkd(Early::get(), 1);
    Early::set(0);
    `checkd(Early::get(), 0);
    e1 = new;
    e2 = new;
    `checkd(e1.c.constraint_mode(), 0);
    n = 0;
    repeat (100) begin
      randomize_result = e1.randomize();
      `checkd(randomize_result, 1);
      if (e1.x >= 10) ++n;
    end
    `checkd(n > 0, 1'b1);
    e2.c.constraint_mode(1);
    `checkd(Early::get(), 1);
    repeat (20) begin
      randomize_result = e1.randomize();
      `checkd(randomize_result, 1);
      `checkd(e1.x < 10, 1'b1);
    end

    // Both on at first, then each apart
    `checkd(d.sa.constraint_mode(), 1);
    `checkd(d.sb.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      `checkd(d.x > 50 && d.x[0], 1'b1);
    end
    d.sb.constraint_mode(0);
    `checkd(d.sa.constraint_mode(), 1);
    n = 0;
    repeat (100) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      `checkd(d.x > 50, 1'b1);
      if (!d.x[0]) ++n;
    end
    `checkd(n > 0, 1'b1);
    d.sb.constraint_mode(1);
    d.sa.constraint_mode(0);
    `checkd(a.sa.constraint_mode(), 0);
    n = 0;
    repeat (100) begin
      randomize_result = a.randomize();
      `checkd(randomize_result, 1);
      if (a.x <= 50) ++n;
    end
    `checkd(n > 0, 1'b1);
    a.sa.constraint_mode(1);

    // Siblings apart
    o1.s1.constraint_mode(0);
    `checkd(o2.s2.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = o2.randomize();
      `checkd(randomize_result, 1);
      `checkd(o2.x > 100, 1'b1);
    end
    o1.s1.constraint_mode(1);

    // The overriding constraint apart from the overridden one
    a.sa.constraint_mode(0);
    `checkd(ov.sa.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = ov.randomize();
      `checkd(randomize_result, 1);
      `checkd(ov.x < 20, 1'b1);
    end
    a.sa.constraint_mode(1);
    ov.sa.constraint_mode(0);
    `checkd(a.sa.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = a.randomize();
      `checkd(randomize_result, 1);
      `checkd(a.x > 50, 1'b1);
    end
    ov.sa.constraint_mode(1);

    // In the holder's solve as in the member's class
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.b.x > 50, 1'b1);
    end
    h.b.sh.constraint_mode(0);
    n = 0;
    repeat (100) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      if (h.b.x <= 50) ++n;
    end
    `checkd(n > 0, 1'b1);
    h.b.sh.constraint_mode(1);
    // Of the holder, not of its member object
    h.constraint_mode(0);
    `checkd(h.c_y.constraint_mode(), 0);
    `checkd(h.b.sh.constraint_mode(), 1);
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.b.x > 50, 1'b1);
    end
    h.constraint_mode(1);

    // Of an object: its own non-static ones, and the static ones of all objects
    m1.constraint_mode(0);
    `checkd(m1.n.constraint_mode(), 0);
    `checkd(m2.n.constraint_mode(), 1);
    `checkd(m1.s.constraint_mode(), 0);
    `checkd(m2.s.constraint_mode(), 0);
    m1.constraint_mode(1);
    `checkd(m2.s.constraint_mode(), 1);
    // The argument is read once
    m1.constraint_mode(next_mode());
    `checkd(mode_calls, 1);
    `checkd(m1.n.constraint_mode(), 0);
    `checkd(m1.s.constraint_mode(), 0);
    m1.constraint_mode(1);
    so.constraint_mode(0);
    `checkd(so.s.constraint_mode(), 0);
    so.constraint_mode(1);
    // The object is read once, also with only static constraints
    so_handle = so;
    get_so().constraint_mode(0);
    `checkd(receiver_calls, 1);
    `checkd(so.s.constraint_mode(), 0);

    // The constraints the object holds: an overridden one is not
    oc.constraint_mode(0);
    `checkd(ob.c.constraint_mode(), 1);
    `checkd(oc.c.constraint_mode(), 0);
    `checkd(oc.d.constraint_mode(), 0);
    oc.constraint_mode(1);
    // Through a handle of the base class, those of the object's class
    ob_oc.constraint_mode(0);
    `checkd(ob.c.constraint_mode(), 1);
    `checkd(oc.c.constraint_mode(), 0);
    `checkd(oc.d.constraint_mode(), 0);
    ob.constraint_mode(0);
    `checkd(ob.c.constraint_mode(), 0);
    ob_oc.constraint_mode(1);
    `checkd(ob.c.constraint_mode(), 0);
    `checkd(oc.c.constraint_mode(), 1);
    ob.constraint_mode(1);
    // Of the classes extended, and not the replaced one, from a class replacing none
    og.constraint_mode(0);
    `checkd(og.g.constraint_mode(), 0);
    `checkd(oc.c.constraint_mode(), 0);
    `checkd(oc.d.constraint_mode(), 0);
    `checkd(ob.c.constraint_mode(), 1);
    og.constraint_mode(1);
    `checkd(oc.d.constraint_mode(), 1);
    d.constraint_mode(0);
    `checkd(d.sa.constraint_mode(), 0);
    `checkd(d.sb.constraint_mode(), 0);
    d.constraint_mode(1);
    `checkd(d.sa.constraint_mode(), 1);
    bb.constraint_mode(0);
    n = 0;
    repeat (100) begin
      randomize_result = bc.randomize();
      `checkd(randomize_result, 1);
      if (bc.x >= 20) ++n;
    end
    `checkd(n > 0, 1'b1);
    n = 0;
    repeat (100) begin
      randomize_result = so.randomize();
      `checkd(randomize_result, 1);
      if (so.x >= 10) ++n;
    end
    `checkd(n > 0, 1'b1);
    nc.constraint_mode(0);
    `checkd(nc.k.constraint_mode(), 0);
    `checkd(nb.k.constraint_mode(), 1);
    randomize_result = lh.randomize();
    `checkd(randomize_result, 1);
    `checkd(lh.leaf.x, 7'd5);
    lhb.constraint_mode(0);
    repeat (20) begin
      randomize_result = lh.randomize();
      `checkd(randomize_result, 1);
      `checkd(lh.leaf.x, 7'd5);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
