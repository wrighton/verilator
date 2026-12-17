// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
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

module t;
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

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
