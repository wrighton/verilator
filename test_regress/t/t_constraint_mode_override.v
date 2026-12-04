// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint replaces one of the same name in a base class (IEEE 1800-2023 18.5.2), so
// constraint_mode() through a handle of any class of the object addresses the object's
// constraint (18.9)

class Base;
  rand bit [7:0] x;
  constraint c { x < 10; }
endclass

class Derived extends Base;
  constraint c { x > 200; }
  constraint other { x != 255; }
endclass

class Further extends Derived;
  constraint c { x inside {[100 : 110]}; }
endclass

module t;
  initial begin
    Derived d;
    Base bh;
    Base b;
    Further f;
    Base bf;
    Derived df;
    int randomize_result;
    d = new;
    bh = d;
    b = new;
    f = new;
    bf = f;
    df = f;

    // Off and on through a handle of the base class
    bh.c.constraint_mode(0);
    `checkd(bh.c.constraint_mode(), 0);
    `checkd(d.c.constraint_mode(), 0);
    randomize_result = d.randomize() with { x == 5; };
    `checkd(randomize_result, 1);
    `checkd(d.x, 5);
    `checkd(d.other.constraint_mode(), 1);
    bh.c.constraint_mode(1);
    `checkd(d.c.constraint_mode(), 1);
    randomize_result = d.randomize();
    `checkd(randomize_result, 1);
    `checkd(d.x > 200, 1);

    // An object of the base class has its own constraint
    b.c.constraint_mode(0);
    randomize_result = b.randomize() with { x == 50; };
    `checkd(randomize_result, 1);
    `checkd(b.x, 50);
    b.c.constraint_mode(1);
    randomize_result = b.randomize();
    `checkd(randomize_result, 1);
    `checkd(b.x < 10, 1);
    `checkd(d.c.constraint_mode(), 1);

    // Two levels of replacement, through handles of both base classes
    bf.c.constraint_mode(0);
    `checkd(df.c.constraint_mode(), 0);
    `checkd(f.c.constraint_mode(), 0);
    randomize_result = f.randomize() with { x == 7; };
    `checkd(randomize_result, 1);
    `checkd(f.x, 7);
    df.c.constraint_mode(1);
    `checkd(bf.c.constraint_mode(), 1);
    randomize_result = f.randomize();
    `checkd(randomize_result, 1);
    `checkd(f.x inside {[100 : 110]}, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
