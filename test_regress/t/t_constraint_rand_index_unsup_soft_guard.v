// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint item reading a value that is not integral through a random index into an array
// not randomized: a soft one is ignored, and a guarded one fails randomize() only where its
// guards, read when it is set up, hold
class Item;
  int v;
endclass

class C;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  rand bit [3:0] x;
  bit en;
  bit en2;
  constraint c_soft {soft a[k] == h;}
  constraint c_x {x == 4'd3;}
  constraint c_guard {
    if (en) {
      if (en2) a[k] == h;
    }
  }
endclass

// An item that is ignored, as an operator in it is not supported, reads such an element: it
// constrains nothing, nor makes randomize() fail
class Ignored;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  rand bit [3:0] x;
  rand bit [3:0] y;
  // verilator lint_off CONSTRAINTIGN
  constraint c {(a[k] == h) || (x ** y == 4'd1);}
  // verilator lint_on CONSTRAINTIGN
endclass

// The guard of a 'disable soft' reads such an element: randomize() fails
class DisableGuard;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  rand bit [3:0] z;
  constraint c_soft {soft z == 4'd5;}
  constraint c_dis {
    if (a[k] == h) {
      disable soft z;
    }
  }
endclass

module t;
  initial begin
    automatic C c = new;
    automatic Ignored ig = new;
    automatic DisableGuard dg = new;
    int ok;
    c.h = new;
    c.a[2] = c.h;
    // The soft item is ignored, and the guarded one constrains nothing
    ok = c.randomize();
    `checkd(ok, 1);
    `checkd(c.x, 4'd3);
    c.en = 1;
    ok = c.randomize();
    `checkd(ok, 1);
    `checkd(c.x, 4'd3);
    // Its guards hold
    c.en2 = 1;
    ok = c.randomize();
    `checkd(ok, 0);
    c.en = 0;
    ok = c.randomize();
    `checkd(ok, 1);
    ig.h = new;
    ig.a[2] = ig.h;
    ok = ig.randomize();
    `checkd(ok, 1);
    dg.h = new;
    dg.a[2] = dg.h;
    ok = dg.randomize();
    `checkd(ok, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
