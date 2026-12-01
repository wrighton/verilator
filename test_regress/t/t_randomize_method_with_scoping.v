// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024-2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

class c1;
      rand int c1_f;
endclass
class c2;
      rand int c2_f;
endclass
localparam int PARAM = 42;
class Cls;
  rand int x;
  int q[$] = {0};
  rand enum {
    ONE_Y,
    TWO_Y
  } y;
  virtual function int get_x();
    return x;
  endfunction
endclass
class SubA extends Cls;
  c1 e = new;
  rand enum {
    AMBIG,
    ONE_A,
    TWO_A
  } en;
  function c1 get_c();
    return e;
  endfunction
  function int op(int v);
    return v + 1;
  endfunction
endclass
class SubB extends Cls;
  int z;
endclass
class SubC extends SubB;
  c2 e = new;
  rand enum {
    AMBIG,
    ONE_B,
    TWO_B
  } en;
  SubA f = new;
  function c2 get_c();
    return e;
  endfunction
  function int op(int v);
    return v - 1;
  endfunction
  function int doit;
    // access ambiguous names so width complains if we miss something
    doit = PARAM;
    if (f.randomize() with { x == local::doit; } != 1) $stop;
    if (f.x != PARAM) $stop;

    f.x = 4;
    x = 5;
    doit = f.randomize() with { x == local::x; };
    if (f.x != x) $stop;

    z = 6;
    doit &= f.randomize() with { x == z; };
    if (f.x != z) $stop;

    doit &= f.randomize() with { e.c1_f == local::e.c2_f; };
    doit &= f.randomize() with { get_x() == local::get_x(); };
    doit &= f.randomize() with { get_c().c1_f == local::get_c().c2_f; };
    doit &= f.randomize() with { (get_c).c1_f == (local::get_c).c2_f; };

    f.y = ONE_Y;
    y = TWO_Y;
    doit &= f.randomize() with { y == local::y; };
    if (f.y != y) $stop;

    f.en = SubA::ONE_A;
    doit &= f.randomize() with { en == AMBIG; };
    if (doit != 1) $stop;
    if (f.en != SubA::AMBIG) $stop;

    doit &= f.randomize() with { x == PARAM; };
    if (doit != 1) $stop;
    if (f.x != PARAM) $stop;

    f.en = SubA::ONE_A;
    doit &= f.randomize() with { en == ONE_A; };
    doit &= f.randomize() with { local::en == local::AMBIG; };
    en = ONE_B;
    doit &= f.randomize() with { local::en == ONE_B; };

    doit &= f.randomize() with { x == local::op(op(0)); };
    if (f.x != 0) $stop;
    doit &= f.randomize() with { x == op(local::op(1)); };
    if (f.x != 1) $stop;
    doit &= f.randomize() with { x == local::op(op(local::op(op(0)))); };
    if (f.x != 0) $stop;
    doit &= f.randomize() with { x == op(local::op(op(local::op(1)))); };
    if (f.x != 1) $stop;
    doit &= f.randomize() with { foreach (q[i]) x == i; };
    if (f.x != 0) $stop;
  endfunction
endclass

// 'local::' only selects the lookup scope, the call is still virtual
class LocalBase;
  Cls c = new;
  virtual function int vf();
    return 1;
  endfunction
  function int doit();
    void'(c.randomize() with { x == local::vf(); });
    return c.x;
  endfunction
endclass
class LocalExt extends LocalBase;
  virtual function int vf();
    return 2;
  endfunction
endclass

// A name qualified by a class or package scope is that scope's, not the randomized
// object's member of the same name (IEEE 1800-2023 18.7)
package scope_pkg;
  int s = 11;
endpackage
class ScopeStatic;
  static int s = 4;
endclass
class ScopeOwn;
  rand int r;
  int s = 100;
  static int t = 3;
endclass
class ScopeCaller;
  int s = 7;
  function int doit(ScopeOwn o);
    int ok = 1;
    ok &= o.randomize() with { ScopeStatic::s == 4; r == ScopeStatic::s + 1; };
    if (o.r != 5) $stop;
    ok &= o.randomize() with { r == ScopeOwn::t; };
    if (o.r != 3) $stop;
    ok &= o.randomize() with { r == local::s; };
    if (o.r != 7) $stop;
    ok &= o.randomize() with { r == s; };
    if (o.r != 100) $stop;
    return ok;
  endfunction
endclass

// A name qualified by a class scope is the caller's member, also the object's when the caller
// randomizes itself
class ScopeBase;
  rand int x;
  rand int y;
  constraint c_x {x inside {[0 : 100]};}
endclass
class ScopeDerived extends ScopeBase;
  function int doit();
    if (this.randomize() with { ScopeBase::x == 5; } != 1) $stop;
    if (x != 5) $stop;
    if (randomize() with { ScopeDerived::x == 6; } != 1) $stop;
    return x;
  endfunction
  // The caller's member, when it is not the object randomized
  function int other(ScopeBase o);
    x = 33;
    if (o.randomize() with { y == ScopeBase::x; } != 1) $stop;
    return o.y;
  endfunction
endclass

module t;
  SubC obj = new;
  LocalExt lext = new;
  ScopeCaller scaller = new;
  ScopeOwn sown = new;
  ScopeDerived sderived = new;
  ScopeBase sown_base = new;

  initial begin
    if (obj.doit != 1) $stop;
    if (lext.doit() != 2) $stop;
    if (scaller.doit(sown) != 1) $stop;
    if (sown.randomize() with { r == scope_pkg::s; } != 1) $stop;
    if (sown.r != 11) $stop;
    if (sderived.doit() != 6) $stop;
    if (sderived.other(sown_base) != 33) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
