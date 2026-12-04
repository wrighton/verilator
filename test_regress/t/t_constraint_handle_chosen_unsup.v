// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A comparison of class handles the solve chooses, which the solver has no value for, as a
// member of a struct a random index selects or a condition on a random value, makes randomize()
// return 0 with a warning while its constraint is active

class Item;
  int v;
endclass

typedef struct {
  Item p;
  int w;
} rec_t;

class C;
  rec_t s[4];
  Item h1;
  Item h2;
  Item h;
  rand Item ra[4];
  rand bit [1:0] k;
  rand bit [3:0] x;
  constraint c_struct {s[k].p == h;}
  constraint c_cond {(k[0] ? h1 : h2) == h;}
  constraint c_null {(k[0] ? h1 : h2) != null;}
  constraint c_rand {ra[k] == h;}
  constraint c_x {x == 4'd5;}
endclass

module t;
  initial begin
    automatic C c = new;
    int ok;
    foreach (c.s[i]) c.s[i].p = new;
    foreach (c.ra[i]) c.ra[i] = new;
    c.h1 = new;
    c.h = c.s[2].p;
    // Each constraint alone, in turn
    c.c_cond.constraint_mode(0);
    c.c_null.constraint_mode(0);
    c.c_rand.constraint_mode(0);
    ok = c.randomize();
    `checkd(ok, 0);
    c.c_struct.constraint_mode(0);
    c.c_cond.constraint_mode(1);
    ok = c.randomize();
    `checkd(ok, 0);
    c.c_cond.constraint_mode(0);
    c.c_null.constraint_mode(1);
    ok = c.randomize();
    `checkd(ok, 0);
    c.c_null.constraint_mode(0);
    c.c_rand.constraint_mode(1);
    ok = c.randomize();
    `checkd(ok, 0);
    // None active
    c.c_rand.constraint_mode(0);
    ok = c.randomize();
    `checkd(ok, 1);
    `checkd(c.x, 4'd5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
