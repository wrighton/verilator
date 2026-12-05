// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024-2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

typedef class LaterTarget;
typedef class LaterPTarget;

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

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

class RandX;
  rand int x;
endclass

module sub_v;
  int v = 3;
endmodule

// randomize() with called on this object from its own methods (IEEE 1800-2023 18.7)
class InClass;
  rand int x;
  int lim = 200;
  function int self_rand(int x);
    return randomize() with { x == local::x; };
  endfunction
  function int self_rand_shadow(int lim);
    return randomize() with { x == lim; };
  endfunction
  function int this_rand(int lim);
    return this.randomize() with { x == local::lim + lim; };
  endfunction
  function int this_rand_arg(int lim);
    return this.randomize(x) with { x == lim - local::lim; };
  endfunction
endclass
class InClassSub extends InClass;
  rand int y;
  function int super_rand(int lim);
    return super.randomize() with { x == local::lim + 1; };
  endfunction
  function int super_rel();
    return super.randomize() with { x == y + 1; };
  endfunction
endclass
// In-class calls in a class extending a parameterized base
class PBase #(
    parameter int W = 8
);
  rand int px;
  int plim = 10;
endclass
class PSub extends PBase #(8);
  function int self_rand(int plim);
    return randomize() with { px == plim; };
  endfunction
  function int local_rand(int plim);
    return randomize() with { px == local::plim; };
  endfunction
  function int this_rand(int plim);
    return this.randomize() with { px == plim + 1; };
  endfunction
endclass
// Parameters of the target class are constants inside 'with' (e.g. a cast width)
class ParamCls #(
    parameter int W = 7
);
  localparam int LP = 3;
  rand bit [W-1:0] x;
  function int self_cast(int v);
    return randomize() with { x == W'(local::v + LP); };
  endfunction
endclass

// Target class defined after the call, inheriting the names the caller also declares
class LaterBase;
  rand int m_v;
  rand int m_w;
endclass
class LaterPBase #(int N = 1);
  rand int m_p;
endclass
class LaterCaller;
  int m_v = 5;
  int m_w = 6;
  int m_p = 7;
  function int doit(LaterTarget t, LaterPTarget pt);
    doit = t.randomize() with { m_v == local::m_v; this.m_w == local::m_w + 1; };
    if (t.m_v != 5) $stop;
    if (t.m_w != 7) $stop;
    t.m_v = 1;
    doit &= t.randomize(m_w);
    if (t.m_v != 1) $stop;
    doit &= pt.randomize() with { m_p == local::m_p; };
    if (pt.m_p != 7) $stop;
  endfunction
endclass
class LaterTarget extends LaterBase;
endclass
class LaterPTarget extends LaterPBase #(2);
endclass

// 'local::' names the caller's object even when it is of the class randomized
class LocalSame;
  rand int x;
  function int doit(LocalSame other);
    x = 9;
    void'(other.randomize() with { x == local::x; });
    return other.x;
  endfunction
endclass

// A static member is the same for the caller and the object randomized
class LocalStatic;
  static rand int s;
  function int doit(LocalStatic other);
    s = 0;
    void'(other.randomize() with { s == 7; });
    return s;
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
    `checkd(o.r, 5);
    ok &= o.randomize() with { r == ScopeOwn::t; };
    `checkd(o.r, 3);
    ok &= o.randomize() with { r == local::s; };
    `checkd(o.r, 7);
    ok &= o.randomize() with { r == s; };
    `checkd(o.r, 100);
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

// Names declared inside the constraint block take precedence over members of the target
class WithScope;
  rand bit [6:0] x;
  rand bit [3:0] a[4];
  int k = 1;
  int item = 9;
  bit [6:0] tbl[4] = '{1, 2, 3, 4};
  function void doit();
    int ok;
    ok = randomize() with { foreach (tbl[k]) x != tbl[k]; x inside {[1:5]}; };
    `checkd(ok, 1);
    `checkd(x, 5);
    ok = randomize() with { foreach (tbl[k]) int'(x) != this.k; x inside {[1:2]}; };
    `checkd(ok, 1);
    `checkd(x, 2);
  endfunction
endclass

module t;
  SubC obj = new;
  LocalExt lext = new;
  WithScope wscope = new;
  sub_v u ();

  // A hierarchical reference after 'local::', in a task
  task automatic check_local_hier();
    RandX r = new;
    if (r.randomize() with { x == local::u.v; } != 1) $stop;
    if (r.x != 3) $stop;
  endtask

  initial begin
    automatic InClassSub ic = new;
    if (ic.self_rand(7) != 1) $stop;
    if (ic.x != 7) $stop;
    if (ic.self_rand_shadow(7) != 1) $stop;
    if (ic.x != 200) $stop;
    if (ic.this_rand(7) != 1) $stop;
    if (ic.x != 207) $stop;
    if (ic.this_rand_arg(7) != 1) $stop;
    if (ic.x != 193) $stop;
    if (ic.super_rand(7) != 1) $stop;
    if (ic.x != 8) $stop;
    repeat (5) begin
      if (ic.super_rel() != 1) $stop;
      if (ic.x != ic.y + 1) $stop;
    end
  end

  initial begin
    automatic PSub ps = new;
    if (ps.self_rand(50) != 1) $stop;
    if (ps.px != 10) $stop;
    if (ps.local_rand(50) != 1) $stop;
    if (ps.px != 50) $stop;
    if (ps.this_rand(50) != 1) $stop;
    if (ps.px != 11) $stop;
  end

  initial begin
    automatic ParamCls #(5) pc = new;
    if (pc.randomize() with { x == W'(LP + 1); } != 1) $stop;
    if (pc.x != 4) $stop;
    if (pc.self_cast(30) != 1) $stop;
    if (pc.x != 1) $stop;  // 33 truncated to 5 bits
  end
  LaterCaller lc = new;
  LaterTarget lt = new;
  LaterPTarget lpt = new;
  LocalSame lsame = new;
  LocalSame lother = new;
  LocalStatic lstatic = new;
  LocalStatic lstatic_other = new;
  ScopeCaller scaller = new;
  ScopeOwn sown = new;
  ScopeDerived sderived = new;
  ScopeBase sown_base = new;

  initial begin
    int ok;
    if (obj.doit != 1) $stop;
    if (lext.doit() != 2) $stop;
    check_local_hier();
    if (lc.doit(lt, lpt) != 1) $stop;
    `checkd(lsame.doit(lother), 9);
    `checkd(lstatic.doit(lstatic_other), 7);
    `checkd(scaller.doit(sown), 1);
    ok = sown.randomize() with { r == scope_pkg::s; };
    `checkd(ok, 1);
    `checkd(sown.r, 11);
    `checkd(sderived.doit(), 6);
    `checkd(sderived.other(sown_base), 33);
    wscope.doit();
    ok = wscope.randomize() with { foreach (tbl[k]) x != tbl[k]; x inside {[1:5]}; };
    `checkd(ok, 1);
    `checkd(wscope.x, 5);
    ok = wscope.randomize() with { foreach (a[k]) a[k] == 4'(k + 3); };
    `checkd(ok, 1);
    `checkd(wscope.a[0], 3);
    `checkd(wscope.a[3], 6);
    `checkd(wscope.k, 1);
    ok = wscope.randomize() with { x == tbl.sum() with (item); };
    `checkd(ok, 1);
    `checkd(wscope.x, 10);
    ok = wscope.randomize() with { foreach (tbl[k]) int'(x) != this.k; x inside {[1:2]}; };
    `checkd(ok, 1);
    `checkd(wscope.x, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
