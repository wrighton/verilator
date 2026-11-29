// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A member read through a null class handle in a constraint fails the randomization only where
// it is evaluated: not in an operand a ?:, &&, || or -> does not evaluate (IEEE 1800-2023
// 11.4.7, 11.4.11, 18.5.12)

class O;
  bit en;
endclass

// Guards over handle states, where the null read is not evaluated
class GuardIf;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (a.en -> b.en) -> k == 1;
    !(a.en -> b.en) -> k == 2;
  }
endclass

class GuardAnd;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    ((a.en && b.en) == 0) -> k == 3;
  }
endclass

// Values over handle states
class ValueCond;
  rand O a;
  rand O b;
  rand O c;
  rand bit [3:0] k;
  constraint cc {k == ((a.en ? b.en : c.en) ? 1 : 2);}
endclass

class ValueAnd;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {k == ((a.en && b.en) ? 1 : 2);}
endclass

class ValueOr;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {k == ((a.en || b.en) ? 1 : 2);}
endclass

class ValueIf;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {k == ((a.en -> b.en) ? 1 : 2);}
endclass

// A guard's && is false where either operand is, and its || true where either is, also where
// the other operand reads a null handle (IEEE 1800-2023 18.5.12)
class SiftAnd;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (a.en && b.en) -> k == 1;
    !(a.en && b.en) -> k == 2;
  }
endclass

class SiftAndRev;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (b.en && a.en) -> k == 1;
    !(b.en && a.en) -> k == 2;
  }
endclass

class SiftOr;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (a.en || b.en) -> k == 1;
    !(a.en || b.en) -> k == 2;
  }
endclass

class SiftOrRev;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (b.en || a.en) -> k == 1;
    !(b.en || a.en) -> k == 2;
  }
endclass

// A guard's -> is the || of its negated antecedent and its consequent (IEEE 1800-2023 11.4.7)
class SiftIf;
  rand O a;
  rand O b;
  rand bit [3:0] k;
  constraint c {
    (a.en -> b.en) -> k == 1;
    !(a.en -> b.en) -> k == 2;
  }
endclass

module t;
  int ok;
  GuardIf gi;
  GuardAnd ga;
  SiftAnd sa;
  SiftAndRev sar;
  SiftOr so;
  SiftOrRev sor;
  SiftIf si;
  ValueCond vc;
  ValueAnd va;
  ValueOr vo;
  ValueIf vi;

  initial begin
    // The consequent of a false antecedent is not read
    gi = new;
    gi.a = new;
    gi.a.en = 0;
    gi.k = 9;
    ok = gi.randomize();
    `checkd(ok, 1);
    `checkd(gi.k, 1);
    // but a true antecedent reads it
    gi.a.en = 1;
    gi.k = 9;
    ok = gi.randomize();
    `checkd(ok, 0);
    `checkd(gi.k, 9);

    ga = new;
    ga.a = new;
    ga.a.en = 0;
    ga.k = 9;
    ok = ga.randomize();
    `checkd(ok, 1);
    `checkd(ga.k, 3);

    // The arm a ?: does not select is not read
    vc = new;
    vc.a = new;
    vc.b = new;
    vc.a.en = 1;
    vc.b.en = 1;
    vc.k = 9;
    ok = vc.randomize();
    `checkd(ok, 1);
    `checkd(vc.k, 1);
    // A null condition is read
    vc.a = null;
    vc.k = 9;
    ok = vc.randomize();
    `checkd(ok, 0);
    `checkd(vc.k, 9);

    va = new;
    va.a = new;
    va.a.en = 0;
    va.k = 9;
    ok = va.randomize();
    `checkd(ok, 1);
    `checkd(va.k, 2);
    va.a.en = 1;
    va.k = 9;
    ok = va.randomize();
    `checkd(ok, 0);
    `checkd(va.k, 9);

    vo = new;
    vo.a = new;
    vo.a.en = 1;
    vo.k = 9;
    ok = vo.randomize();
    `checkd(ok, 1);
    `checkd(vo.k, 1);
    vo.a.en = 0;
    vo.k = 9;
    ok = vo.randomize();
    `checkd(ok, 0);
    `checkd(vo.k, 9);

    vi = new;
    vi.a = new;
    vi.a.en = 0;
    vi.k = 9;
    ok = vi.randomize();
    `checkd(ok, 1);
    `checkd(vi.k, 1);
    vi.a.en = 1;
    vi.b = new;
    vi.b.en = 0;
    vi.k = 9;
    ok = vi.randomize();
    `checkd(ok, 1);
    `checkd(vi.k, 2);

    // With a null, a false operand decides an &&, a true one an ||, in either order
    sa = new;
    sa.b = new;
    sa.b.en = 0;
    sa.k = 9;
    ok = sa.randomize();
    `checkd(ok, 1);
    `checkd(sa.k, 2);
    sar = new;
    sar.b = new;
    sar.b.en = 0;
    sar.k = 9;
    ok = sar.randomize();
    `checkd(ok, 1);
    `checkd(sar.k, 2);
    so = new;
    so.b = new;
    so.b.en = 1;
    so.k = 9;
    ok = so.randomize();
    `checkd(ok, 1);
    `checkd(so.k, 1);
    sor = new;
    sor.b = new;
    sor.b.en = 1;
    sor.k = 9;
    ok = sor.randomize();
    `checkd(ok, 1);
    `checkd(sor.k, 1);
    // but not an operand that does not decide
    sa.b.en = 1;
    sa.k = 9;
    ok = sa.randomize();
    `checkd(ok, 0);
    `checkd(sa.k, 9);
    sor.b.en = 0;
    sor.k = 9;
    ok = sor.randomize();
    `checkd(ok, 0);
    `checkd(sor.k, 9);

    // With a null antecedent, a true consequent decides the ->, a false one does not
    si = new;
    si.b = new;
    si.b.en = 1;
    si.k = 9;
    ok = si.randomize();
    `checkd(ok, 1);
    `checkd(si.k, 1);
    si.b.en = 0;
    si.k = 9;
    ok = si.randomize();
    `checkd(ok, 0);
    `checkd(si.k, 9);
    // and with a null consequent, a false antecedent does
    si.a = new;
    si.a.en = 0;
    si.b = null;
    si.k = 9;
    ok = si.randomize();
    `checkd(ok, 1);
    `checkd(si.k, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
