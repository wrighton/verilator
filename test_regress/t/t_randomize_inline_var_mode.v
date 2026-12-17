// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.11: randomize(args) makes a non-rand member random only for
// that call. IEEE 1800-2023 18.8: an object-wide rand_mode() acts on the
// random variables of the object only, so it never makes a non-rand member random.

class Item;
  rand bit [6:0] va;
  longint wd;
  constraint c_wd {wd >= 1000;}
  function void set_modes(bit on);
    rand_mode(on);
  endfunction
endclass

class Base;
  rand bit [14:0] pa;
endclass

class Derived extends Base;
  bit [32:0] dw;
  constraint c_dw {dw >= 1000;}
endclass

class Plain;
  rand bit [30:0] ra;
  bit [30:0] nr;
endclass

class Holder;
  Item c = new;
endclass

class Counted;
  rand bit [6:0] r1;
  rand bit [6:0] r2;
  bit [30:0] nr;
  int calls;
  function bit on();
    calls++;
    return 1;
  endfunction
endclass

class InCtor;
  bit [30:0] nr;
  rand bit [30:0] ra;
  function new();
    nr = 123;
    for (int i = 0; i < 20; i++) begin
      void'(randomize());
      `checkd(nr, 123);
    end
    rand_mode(1);
    for (int i = 0; i < 20; i++) begin
      void'(randomize());
      `checkd(nr, 123);
    end
    ra = 456;
    rand_mode(0);
    for (int i = 0; i < 20; i++) begin
      void'(randomize());
      `checkd(nr, 123);
      `checkd(ra, 456);
    end
  endfunction
endclass

class WithStatic;
  rand bit [6:0] y;
  bit [6:0] x;
  static rand bit [6:0] s;
endclass

class OffInPre;
  rand bit [6:0] va;
  longint wd;
  function void pre_randomize();
    rand_mode(0);
  endfunction
endclass

module t;
  Holder holder = new;
  int geth_calls;
  function automatic Holder geth();
    geth_calls++;
    return holder;
  endfunction
  int toggle_calls;
  function automatic bit toggle();
    toggle_calls++;
    return toggle_calls[0];
  endfunction

  initial begin
    begin  // Test: object-wide rand_mode(1) after randomize(args)
      automatic Item o = new;
      automatic int rv;
      rv = o.randomize(wd, va);
      `checkd(rv, 1);
      o.rand_mode(1);
      o.wd = -5;
      rv = o.randomize();
      `checkd(rv, 0);
      `checkd(o.wd, -5);
    end
    begin  // Test: object-wide rand_mode(1) before randomize(args)
      automatic Item o = new;
      automatic int rv;
      o.rand_mode(1);
      rv = o.randomize(wd, va);
      `checkd(rv, 1);
      `checkd(o.wd >= 1000, 1'b1);
      o.wd = -5;
      rv = o.randomize();
      `checkd(rv, 0);
      `checkd(o.wd, -5);
    end
    begin  // Test: rand_mode(1) of the object from its own method
      automatic Item o = new;
      automatic int rv;
      rv = o.randomize(wd, va);
      `checkd(rv, 1);
      o.set_modes(1);
      o.wd = -5;
      rv = o.randomize();
      `checkd(rv, 0);
      `checkd(o.wd, -5);
    end
    begin  // Test: object-wide rand_mode still controls rand members
      automatic Item o = new;
      automatic int rv;
      automatic bit changed = 0;
      o.rand_mode(0);
      o.va = 5;
      o.wd = 2000;
      rv = o.randomize();
      `checkd(rv, 1);
      `checkd(o.va, 5);
      `checkd(o.wd, 2000);
      o.rand_mode(1);
      for (int i = 0; i < 20; i++) begin
        rv = o.randomize();
        `checkd(rv, 1);
        `checkd(o.wd, 2000);
        if (o.va != 5) changed = 1;
      end
      `checkd(changed, 1'b1);
      // randomize(args) still makes the non-rand member random for the call
      o.wd = -5;
      rv = o.randomize(wd, va);
      `checkd(rv, 1);
      `checkd(o.wd >= 1000, 1'b1);
    end
    begin  // Test: object-wide rand_mode(1) through a base class handle
      automatic Derived d = new;
      automatic Base b = d;
      automatic int rv;
      rv = d.randomize(dw, pa);
      `checkd(rv, 1);
      b.rand_mode(1);
      d.dw = 5;
      rv = d.randomize();
      `checkd(rv, 0);
      `checkd(d.dw, 5);
    end
    begin  // Test: object-wide rand_mode(1) of a class without constraints
      automatic Plain p = new;
      automatic int rv;
      automatic bit changed = 0;
      p.ra = 3;
      rv = p.randomize(nr, ra);
      `checkd(rv, 1);
      p.rand_mode(1);
      p.nr = 7;
      p.ra = 3;
      for (int i = 0; i < 20; i++) begin
        rv = p.randomize();
        `checkd(rv, 1);
        `checkd(p.nr, 7);
        if (p.ra != 3) changed = 1;
      end
      `checkd(changed, 1'b1);
    end
    begin  // Test: the object of an object-wide rand_mode() is evaluated once
      automatic Item c = holder.c;
      automatic int rv;
      rv = c.randomize(wd, va);
      `checkd(rv, 1);
      geth().c.rand_mode(1);
      `checkd(geth_calls, 1);
      c.wd = -5;
      rv = c.randomize();
      `checkd(rv, 0);
      `checkd(c.wd, -5);
    end
    begin  // Test: the object-wide rand_mode() argument is evaluated once
      automatic Counted c = new;
      automatic int rv;
      rv = c.randomize(nr);
      `checkd(rv, 1);
      c.rand_mode(c.on());
      `checkd(c.calls, 1);
    end
    begin  // Test: the argument sets the static rand members of the object too
      automatic WithStatic w = new;
      automatic int rv;
      rv = w.randomize(x);
      `checkd(rv, 1);
      w.rand_mode(0);
      w.rand_mode(toggle());
      `checkd(toggle_calls, 1);
      `checkd(w.y.rand_mode(), 1);
      `checkd(w.s.rand_mode(), 1);
    end
    begin  // Test: object-wide rand_mode() in the constructor
      automatic InCtor o = new;
      automatic int rv;
      rv = o.randomize(nr);
      `checkd(rv, 1);
    end
    begin  // Test: object-wide rand_mode(0) in pre_randomize() of randomize(args)
      automatic OffInPre o = new;
      automatic int rv;
      for (int i = 0; i < 10; i++) begin
        o.wd = 5;
        o.va = 3;
        rv = o.randomize(wd, va);
        `checkd(rv, 1);
        `checkd(o.wd, 5);
        `checkd(o.va, 3);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
