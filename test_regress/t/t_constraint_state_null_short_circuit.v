// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A member read through a null class handle in a constraint guard fails the randomization only
// where it is evaluated: not in an operand an &&, || or -> does not evaluate (IEEE 1800-2023
// 11.4.7, 18.5.12)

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

module t;
  int ok;
  GuardIf gi;
  GuardAnd ga;
  SiftAnd sa;
  SiftAndRev sar;
  SiftOr so;
  SiftOrRev sor;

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

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
