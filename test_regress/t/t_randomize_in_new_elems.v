// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element of an associative array, of structs or not, which only the constraints of a
// derived class read, removed after a randomize() of an object of the base class, is not written
// by the next randomize(), nor is the storage it had, whatever reuses it; nor for a derived
// object, whose constraints on the array still hold, as do those of a class on an element added
// after the first randomize()

typedef struct {
  rand bit [6:0] f;
  rand bit [14:0] g;
} Entry;

class Base;
  rand Entry values[int];
  rand Entry named[string];
  rand bit [6:0] vals[int];
  rand bit [6:0] u[int];
  rand bit [6:0] x;
  constraint c_x {x < 7'd100;}
endclass

class Derived extends Base;
  constraint c_values {
    values[-7].f == 7'd77;
    named["k"].f == 7'd73;
    vals[-7] == 7'd75;
    unique {u};
  }
endclass

class Named;
  rand Entry v[int];
  constraint c {v[1].f == 7'd5;}
endclass

class NamedDerived extends Named;
  constraint c {v[2].f == 7'd6;}
endclass

// A further derived class overriding a constraint on a fixed array of dynamic arrays
class FixBase;
  rand bit [6:0] fa[2][];
  rand bit [6:0] x;
  constraint c_x {x < 7'd100;}
endclass

class FixDerived extends FixBase;
  constraint c_fa {foreach (fa[i, j]) fa[i][j] == 7'(10 + i);}
endclass

class FixDerived2 extends FixDerived;
  constraint c_fa {foreach (fa[i, j]) fa[i][j] == 7'(20 + i);}
endclass

module t;
  initial begin
    Base b;
    Derived d;
    Named n;
    NamedDerived nd;
    Entry other[int];
    Entry others[string];
    bit [6:0] otherv[int];
    bit [6:0] otheru[int];
    FixDerived2 fd2;
    int sizes[3];
    int ok;
    b = new;
    b.values[1] = '{f: 0, g: 0};
    b.named["a"] = '{f: 0, g: 0};
    b.vals[1] = 0;
    b.u[1] = 0;
    ok = b.randomize();
    `checkd(ok, 1);
    b.values.delete(1);
    b.named.delete("a");
    b.vals.delete(1);
    b.u.delete(1);
    other[1] = '{f: 11, g: 22};
    others["a"] = '{f: 33, g: 44};
    otherv[1] = 7'd99;
    otheru[1] = 7'd98;
    repeat (3) begin
      ok = b.randomize();
      `checkd(ok, 1);
      `checkd(b.values.size(), 0);
      `checkd(b.named.size(), 0);
      `checkd(b.vals.size(), 0);
      `checkd(otherv[1], 99);
      `checkd(otheru[1], 98);
      `checkd(other[1].f, 11);
      `checkd(other[1].g, 22);
      `checkd(others["a"].f, 33);
      `checkd(others["a"].g, 44);
    end
    d = new;
    d.values[1] = '{f: 0, g: 0};
    d.values[-7] = '{f: 0, g: 0};
    d.named["k"] = '{f: 0, g: 0};
    d.vals[-7] = 0;
    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(d.values[-7].f, 77);
    d.values.delete(1);
    other[2] = '{f: 55, g: 66};
    repeat (3) begin
      ok = d.randomize();
      `checkd(ok, 1);
      `checkd(d.values.size(), 1);
      `checkd(d.values[-7].f, 77);
      `checkd(d.named["k"].f, 73);
      `checkd(d.vals[-7], 75);
      `checkd(other[2].f, 55);
      `checkd(other[2].g, 66);
    end
    n = new;
    nd = new;
    n.v[1] = '{f: 0, g: 0};
    nd.v[1] = '{f: 0, g: 0};
    nd.v[2] = '{f: 0, g: 0};
    ok = n.randomize();
    `checkd(ok, 1);
    ok = nd.randomize();
    `checkd(ok, 1);
    n.v[3] = '{f: 0, g: 0};
    nd.v[3] = '{f: 0, g: 0};
    repeat (3) begin
      ok = n.randomize();
      `checkd(ok, 1);
      `checkd(n.v[1].f, 5);
      ok = nd.randomize();
      `checkd(ok, 1);
      `checkd(nd.v[2].f, 6);
    end
    // Resized after the first call
    sizes = '{3, 1, 5};
    fd2 = new;
    foreach (sizes[k]) begin
      foreach (fd2.fa[i]) fd2.fa[i] = new[sizes[k] + i];
      ok = fd2.randomize();
      `checkd(ok, 1);
      foreach (fd2.fa[i]) `checkd(fd2.fa[i].size(), sizes[k] + i);
      foreach (fd2.fa[i, j]) `checkd(fd2.fa[i][j], 7'(20 + i));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
