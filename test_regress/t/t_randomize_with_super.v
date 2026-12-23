// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  int a;
  int b;
} pair_t;

class Item;
  int v;
endclass

class Top;
  int k = 1;
endclass

class Base extends Top;
  localparam int P = 6;
  int k = 5;
  static int sk = 7;
  rand bit [6:0] r;
  pair_t s = '{1, 2};
  Item h = new;
  function int f();
    return 5;
  endfunction
  virtual function int vf();
    return 50;
  endfunction
endclass

class Derived extends Base;
  localparam int P = 60;
  rand bit [6:0] x;
  rand bit [6:0] y;
  int k = 9;
  int sk = 70;
  int r = 3;
  pair_t s = '{10, 20};
  Item h = new;
  function int f();
    return 9;
  endfunction
  virtual function int vf();
    return 90;
  endfunction

  // Parameters of the same name in the base and derived class, in a method never called
  function int params();
    return randomize() with { int'(x) != super.P + P; };
  endfunction

  function void check();
    int i;
    repeat (20) begin
      i = randomize() with {
        int'(x) != super.k;
        x inside {[5 : 6]};
      };
      `checkd(i, 1);
      `checkd(x, 6);
    end
    i = this.randomize() with { int'(x) == this.k + super.k + k; };
    `checkd(i, 1);
    `checkd(x, 23);
    i = randomize() with { int'(x) == k - super.k + 10; };
    `checkd(i, 1);
    `checkd(x, 14);
    i = randomize() with { int'(x) == super.sk + sk; };
    `checkd(i, 1);
    `checkd(x, 77);
    i = randomize() with { int'(x) == super.f() * 10 + f(); };
    `checkd(i, 1);
    `checkd(x, 59);
    i = randomize() with { int'(x) == super.vf() - vf() + 41; };
    `checkd(i, 1);
    `checkd(x, 1);
    h.v = 40;
    super.h.v = 4;
    i = randomize() with { int'(x) == super.h.v + h.v + super.s.b + s.a; };
    `checkd(i, 1);
    `checkd(x, 56);
    // Random base class member hidden by a non-random derived one
    i = randomize() with {
      super.r inside {[2 : 3]};
      int'(x) == int'(super.r) + 1;
    };
    `checkd(i, 1);
    `checkd(super.r + 1, x);
    `checkd(r, 3);
    y = 7;
    i = randomize(x) with { int'(x) == super.k + int'(y); };
    `checkd(i, 1);
    `checkd(x, 12);
    `checkd(y, 7);
  endfunction
endclass

class Leaf extends Derived;
  int k = 11;
  function void check_leaf();
    int i;
    i = randomize() with { int'(x) == super.k * 10 + k; };
    `checkd(i, 1);
    `checkd(x, 101);
  endfunction
endclass

class SkipBase extends Top;
endclass

class SkipDerived extends SkipBase;
  rand bit [6:0] x;
  int k = 4;
  function void check();
    int i;
    i = randomize() with { int'(x) == super.k * 10 + k; };
    `checkd(i, 1);
    `checkd(x, 14);
  endfunction
endclass

module t;
  initial begin
    Derived d;
    Leaf l;
    SkipDerived sd;
    d = new;
    d.check();
    l = new;
    l.check_leaf();
    sd = new;
    sd.check();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
