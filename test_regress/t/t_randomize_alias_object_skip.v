// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reads through non-rand class handles that are not read by their object are warned of, once
// for each place, where randomize() randomizes their object, and not elsewhere

class Item;
  rand bit [1:0] kind;
endclass

class Wide extends Item;
  rand bit [99:0] big;
  rand bit [3:0] arr[2];
  rand bit [2:0] tag;
endclass

class Flags;
  function bit [2:0] same(bit [2:0] v);
    return v;
  endfunction
endclass

class Skip;
  rand Item r;
  Wide w;
  Flags g;
  bit [99:0] bmin;
  bit [3:0] amax = 4'd15;
  bit [2:0] tmax = 3'd7;
  constraint c_r {r.kind != 2'd3;}
  constraint c_big {w.big >= bmin;}
  constraint c_arr {w.arr[0] <= amax;}
  constraint c_arg {g.same(w.tag) <= tmax;}
  constraint c_real {real'(w.tag) <= 7.5;}
  function new;
    Wide d = new;
    r = d;
    w = d;
    g = new;
  endfunction
endclass

// A randc member no constraint of its object names: its value, as a variable of the read would
// not cycle with it, warned of; it still cycles
class Cycled extends Item;
  randc bit [1:0] c;
endclass

class Cycle;
  rand Item r;
  Cycled x;
  rand bit [3:0] v;
  constraint c_r {r.kind != 2'd3;}
  constraint c_c {v[1:0] == x.c;}
  function new;
    Cycled d = new;
    r = d;
    x = d;
  endfunction
endclass

// An object behind a rand handle of a class whose objects are randomized by their own
// randomize(), here as it constrains the size of a rand array: its member is read as its value,
// warned of, though it is a random variable of the call (IEEE 1800-2023 18.5.8)
class Sizes;
  rand bit [3:0] k;
  rand bit [3:0] q[];
  constraint c_q {q.size() < 3;}
endclass

class Sized extends Sizes;
  rand bit [3:0] extra;
  constraint c_e {extra < 4'd4;}
endclass

class Own;
  rand Sizes h;
  Sized x;
  constraint c_o {h.k != 4'd0;}
  constraint c_x {x.extra != 4'd15;}
  function new;
    Sized d = new;
    h = d;
    x = d;
  endfunction
endclass

module t;
  initial begin
    automatic Skip s = new;
    automatic Wide other = new;
    automatic Cycle cy = new;
    automatic Own ow = new;
    automatic bit [3:0] used;
    automatic int ok;
    for (int n = 0; n < 10; ++n) begin
      ok = s.randomize();
      `checkd(ok, 1);
    end
    // Not the object randomize() randomizes
    s.w = other;
    for (int n = 0; n < 10; ++n) begin
      ok = s.randomize();
      `checkd(ok, 1);
    end
    // Each cycle of the randc member takes its four values
    for (int n = 0; n < 8; ++n) begin
      if (n % 4 == 0) used = 0;
      ok = cy.randomize();
      `checkd(ok, 1);
      `checkd(used[cy.x.c], 1'b0);
      used[cy.x.c] = 1'b1;
    end
    // Its own constraint holds
    for (int n = 0; n < 10; ++n) begin
      ok = ow.randomize();
      `checkd(ok, 1);
      `checkd(ow.x.extra < 4'd4, 1);
    end
    // Of the value 15, which the constraint reading it excludes
    ow.x.extra = 4'd15;
    void'(ow.randomize());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
