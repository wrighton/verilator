// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint on the size of an array constrained only through its size holds when randomize(),
// or randomize() with, also solves arrays whose elements are constrained

class Rel;
  rand bit [7:0] a[$];
  rand bit [7:0] store[$];
  rand bit [1:0] n;
  constraint c {
    a.size() inside {[1 : 3]};
    foreach (a[i]) a[i] < 8;
    unique {a};
    store.size() == int'(n) + 1;
  }
endclass

class Base;
  rand bit [7:0] d[];
  rand bit [2:0] m;
  constraint c_d {d.size() == int'(m);}
endclass

class Derived extends Base;
  rand bit [7:0] q[$];
  constraint c_q {
    q.size() inside {[2 : 4]};
    foreach (q[i]) q[i] == 8'(i);
  }
endclass

class Inl;
  rand bit [7:0] a[$];
  rand bit [7:0] store[$];
  rand bit [1:0] n;
  constraint c {
    a.size() inside {[1 : 3]};
    foreach (a[i]) a[i] < 8;
  }
endclass

// The size-only array's constraint in the class, the element constraint inline
class Inl2;
  rand bit [7:0] a[$];
  rand bit [7:0] s[$];
  rand bit [2:0] n;
  constraint c {
    s.size() == int'(n) + 1;
    a.size() inside {[1 : 3]};
  }
endclass

module t;
  initial begin
    automatic Rel r = new;
    automatic Derived d = new;
    automatic Inl l = new;
    automatic Inl2 l2 = new;
    int randomize_result;
    repeat (20) begin
      randomize_result = r.randomize();
      `checkd(randomize_result, 1)
      `checkd(r.store.size(), int'(r.n) + 1)
      `checkd(r.a.size() inside {[1 : 3]}, 1'b1)
      randomize_result = d.randomize();
      `checkd(randomize_result, 1)
      `checkd(d.d.size(), int'(d.m))
      foreach (d.q[i]) `checkd(d.q[i], 8'(i))
      randomize_result = l.randomize() with {store.size() == int'(n) + 2;};
      `checkd(randomize_result, 1)
      `checkd(l.store.size(), int'(l.n) + 2)
      randomize_result = l2.randomize() with {foreach (a[i]) a[i] == 8'(i);};
      `checkd(randomize_result, 1)
      `checkd(l2.s.size(), int'(l2.n) + 1)
      foreach (l2.a[i]) `checkd(l2.a[i], 8'(i))
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
