// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Modes set and read by initializers of properties, before the statements of new()
class Early;
  rand bit [30:0] x = 31'd123;
  rand bit [30:0] y = 31'd456;
  constraint c {y > 31'd1000;}
  int k = off();
  int r = randomize();
  int got_x = x.rand_mode();
  int got_c = c.constraint_mode();
  function int off();
    x.rand_mode(0);
    c.constraint_mode(0);
    return 0;
  endfunction
endclass

// Read before any is set
class EarlyGet;
  rand bit [6:0] x;
  int got = x.rand_mode();
endclass

// A whole-object rand_mode(0) by an initializer, then randomize() by another
class EarlyWhole;
  rand bit [30:0] x = 31'd123;
  int k = off();
  int r = randomize();
  function int off();
    rand_mode(0);
    return 0;
  endfunction
endclass

// The constructor of a base class with no rand variables calls a virtual method setting the
// mode of a variable of the class of the object
class NoRandRoot;
  int k;
  function new();
    k = hook();
  endfunction
  virtual function int hook();
    return 0;
  endfunction
endclass

class HookDerived extends NoRandRoot;
  rand bit [6:0] y;
  virtual function int hook();
    y.rand_mode(0);
    return y.rand_mode();
  endfunction
endclass

// An initializer of a derived class sets the mode of a variable of its base class, after
// super.new()
class InitBaseVar;
  rand bit [6:0] b;
endclass

class InitDerivedVar extends InitBaseVar;
  rand bit [6:0] d;
  int k = off_b();
  function int off_b();
    b.rand_mode(0);
    return 0;
  endfunction
endclass

// pre_randomize() turning a variable off before the first solve
class PreOff;
  rand bit [30:0] x = 31'd123;
  function void pre_randomize();
    x.rand_mode(0);
  endfunction
endclass

// Through a handle of a base class, the rand variables of the class of the object
class WholeBase;
  rand bit [6:0] r;
endclass

class WholeDerived extends WholeBase;
  rand bit [6:0] n;
endclass

// Randomized by an initializer, before new() of the derived class ran its statements
class InitBase;
  rand bit base_field;
endclass

class InitDerived extends InitBase;
  rand bit [30:0] x = 31'd123;
  int ok = randomize();
endclass

// A mode set and read by an argument of super.new(), which runs before any initializer
class ArgBase;
  int seen;
  function new(int n);
    seen = n;
  endfunction
endclass

class ArgDerived extends ArgBase;
  rand bit [30:0] y = 31'd123;
  rand bit [6:0] z;
  constraint c {z > 7'd100;}
  int rc = randomize();
  function int init_arg();
    automatic int initial_mode = y.rand_mode() + c.constraint_mode();
    y.rand_mode(0);
    c.constraint_mode(0);
    return initial_mode * 10 + y.rand_mode() + c.constraint_mode();
  endfunction
  function new();
    super.new(init_arg());
  endfunction
endclass

// A copy made then, whose modes are those of the object, all on
class CopyRoot;
  rand bit [6:0] x;
  function new(CopyRoot c);
  endfunction
endclass

class CopyDerived extends CopyRoot;
  static CopyDerived early;
  rand bit [6:0] y;
  function new();
    super.new(snap());
  endfunction
  function CopyRoot snap();
    early = new this;
    return null;
  endfunction
endclass

// Copies made by an argument of super.new(), then randomized: with a list of variables, with
// null, and with a rand member object whose callbacks run
class ListRoot;
  function new(int n);
  endfunction
endclass

typedef class ListDerived;
ListDerived list_early;

class ListDerived extends ListRoot;
  rand bit [30:0] x;
  rand bit [30:0] y;
  int pre_x;
  int pre_y;
  function void pre_randomize();
    pre_x = x.rand_mode();
    pre_y = y.rand_mode();
  endfunction
  function new();
    super.new(snap());
  endfunction
  function int snap();
    list_early = new this;
    return 0;
  endfunction
endclass

class NullDerived extends ListRoot;
  static NullDerived early;
  rand bit x;
  constraint c {1'b0;}
  function new();
    super.new(snap());
  endfunction
  function int snap();
    early = new this;
    return 0;
  endfunction
endclass

class Child;
  rand bit [6:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class ChildDerived extends ListRoot;
  static ChildDerived early;
  rand Child child;
  function new();
    super.new(snap());
  endfunction
  function int snap();
    child = new;
    early = new this;
    return 0;
  endfunction
endclass

// A copy has the modes of its original when copied, then its own
class Shallow;
  rand bit [6:0] p;
  constraint cs {p > 7'd5;}
endclass

// Modes through a receiver whose expression has an effect
class Counted;
  static Counted obj;
  static int calls;
  rand bit [6:0] y;
  constraint c {y > 7'd10;}
  static function Counted get();
    ++calls;
    return obj;
  endfunction
endclass

module t;
  initial begin
    automatic Early e = new;
    automatic EarlyGet eg = new;
    automatic EarlyWhole ew = new;
    automatic HookDerived hd = new;
    automatic InitDerivedVar idv = new;
    automatic PreOff po = new;
    automatic WholeDerived wd = new;
    automatic WholeBase wh = wd;
    automatic InitDerived ind = new;
    automatic InitBase inb = ind;
    automatic ArgDerived ad = new;
    automatic CopyDerived cpd = new;
    automatic ListDerived ld = new;
    automatic NullDerived nd = new;
    automatic ChildDerived cdv = new;
    automatic Shallow sh = new;
    automatic Shallow shc;
    int randomize_result;
    `checkd(e.r, 1);
    `checkd(e.x, 31'd123);
    `checkd(e.got_x, 0);
    `checkd(e.got_c, 0);
    `checkd(e.x.rand_mode(), 0);
    `checkd(e.c.constraint_mode(), 0);
    `checkd(eg.got, 1);
    `checkd(ew.r, 1);
    `checkd(ew.x, 31'd123);
    `checkd(ew.x.rand_mode(), 0);
    `checkd(hd.k, 0);
    `checkd(hd.y.rand_mode(), 0);
    hd.y = 7'd77;
    randomize_result = hd.randomize();
    `checkd(randomize_result, 1);
    `checkd(hd.y, 7'd77);
    `checkd(idv.b.rand_mode(), 0);
    `checkd(idv.d.rand_mode(), 1);
    randomize_result = po.randomize();
    `checkd(randomize_result, 1);
    `checkd(po.x, 31'd123);
    wd.n = 7'd25;
    wh.rand_mode(0);
    repeat (10) begin
      randomize_result = wd.randomize();
      `checkd(randomize_result, 1);
      `checkd(wd.n, 7'd25);
    end
    `checkd(ind.ok, 1);
    `checkd(ind.x.rand_mode(), 1);
    inb.rand_mode(0);
    `checkd(ind.x.rand_mode(), 0);
    `checkd(ad.seen, 20);
    `checkd(ad.rc, 1);
    `checkd(ad.y, 31'd123);
    `checkd(ad.y.rand_mode(), 0);
    `checkd(ad.c.constraint_mode(), 0);
    `checkd(CopyDerived::early.y.rand_mode(), 1);
    `checkd(CopyDerived::early.x.rand_mode(), 1);
    // A set mode reads back through a static handle
    CopyDerived::early.x.rand_mode(0);
    `checkd(CopyDerived::early.x.rand_mode(), 0);
    CopyDerived::early.x.rand_mode(1);
    CopyDerived::early.y.rand_mode(0);
    `checkd(CopyDerived::early.y.rand_mode(), 0);
    `checkd(CopyDerived::early.x.rand_mode(), 1);
    list_early.x = 31'd123;
    randomize_result = list_early.randomize(y);
    `checkd(randomize_result, 1);
    `checkd(list_early.pre_x, 0);
    `checkd(list_early.pre_y, 1);
    `checkd(list_early.x, 31'd123);
    randomize_result = NullDerived::early.randomize(null);
    `checkd(randomize_result, 0);
    randomize_result = ChildDerived::early.randomize();
    `checkd(randomize_result, 1);
    `checkd(ChildDerived::early.child.pre, 1);
    `checkd(ChildDerived::early.child.post, 1);
    sh.p.rand_mode(0);
    sh.cs.constraint_mode(0);
    shc = new sh;
    `checkd(shc.p.rand_mode(), 0);
    `checkd(shc.cs.constraint_mode(), 0);
    shc.p.rand_mode(1);
    shc.cs.constraint_mode(1);
    `checkd(sh.p.rand_mode(), 0);
    `checkd(sh.cs.constraint_mode(), 0);
    `checkd(shc.p.rand_mode(), 1);
    `checkd(shc.cs.constraint_mode(), 1);
    begin
      int r1, r2, c1, c2;
      Counted::obj = new;
      r1 = Counted::get().y.rand_mode();
      c1 = Counted::get().c.constraint_mode();
      Counted::get().y.rand_mode(0);
      Counted::get().c.constraint_mode(0);
      r2 = Counted::get().y.rand_mode();
      c2 = Counted::get().c.constraint_mode();
      `checkd(Counted::calls, 6);
      `checkd(r1, 1);
      `checkd(r2, 0);
      `checkd(c1, 1);
      `checkd(c2, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
