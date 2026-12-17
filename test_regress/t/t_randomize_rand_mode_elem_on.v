// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// rand_mode(1) of an element after rand_mode(0) of its whole array or object
// turns that element alone back on (IEEE 1800-2023 18.8)

class Item;
  rand bit [7:0] v;
endclass

// Randomized without the solver
class Basic;
  rand bit [7:0] f[3];
  rand bit [7:0] d[];
  rand bit [7:0] q[$];
  rand Item h[];
  function new();
    d = new[3];
    q = '{0, 0, 0};
    h = new[2];
    foreach (h[i]) h[i] = new;
  endfunction
  function void self_off_on();
    f.rand_mode(0);
    f[2].rand_mode(1);
  endfunction
endclass

// Only element modes, no mode of the whole array
class ElemOnly;
  rand bit [7:0] f[2];
endclass

module t;
  Basic b;
  ElemOnly e;
  int calls;

  function int index_fn();
    b.f.rand_mode(0);
    return 1;
  endfunction
  function bit on_arg();
    calls++;
    return 1'b1;
  endfunction
  function Basic get_b();
    calls++;
    return b;
  endfunction

  // Whether randomize() changes element i of b.f, b.d and b.q, seeded from 8'h5a
  function automatic bit f_changes(int i);
    repeat (20) begin
      b.f[i] = 8'h5a;
      void'(b.randomize());
      if (b.f[i] != 8'h5a) return 1;
    end
    return 0;
  endfunction
  function automatic bit d_changes(int i);
    repeat (20) begin
      b.d[i] = 8'h5a;
      void'(b.randomize());
      if (b.d[i] != 8'h5a) return 1;
    end
    return 0;
  endfunction
  function automatic bit q_changes(int i);
    repeat (20) begin
      b.q[i] = 8'h5a;
      void'(b.randomize());
      if (b.q[i] != 8'h5a) return 1;
    end
    return 0;
  endfunction
  function automatic bit h_changes(int i);
    repeat (20) begin
      b.h[i].v = 8'h5a;
      void'(b.randomize());
      if (b.h[i].v != 8'h5a) return 1;
    end
    return 0;
  endfunction

  initial begin
    b = new;

    // Fixed-size array
    b.f.rand_mode(0);
    b.f[1].rand_mode(1);
    `checkd(b.f[0].rand_mode(), 0);
    `checkd(b.f[1].rand_mode(), 1);
    `checkd(b.f[2].rand_mode(), 0);
    `checkd(f_changes(0), 0);
    `checkd(f_changes(1), 1);
    `checkd(f_changes(2), 0);
    // Again for the whole array: all off, then all on
    b.f.rand_mode(0);
    `checkd(b.f[1].rand_mode(), 0);
    `checkd(f_changes(1), 0);
    b.f.rand_mode(1);
    `checkd(b.f[0].rand_mode(), 1);
    `checkd(f_changes(0), 1);
    `checkd(f_changes(2), 1);

    // Dynamic array and queue
    b.d.rand_mode(0);
    b.q.rand_mode(0);
    b.d[2].rand_mode(1);
    b.q[0].rand_mode(1);
    `checkd(b.d[0].rand_mode(), 0);
    `checkd(b.d[2].rand_mode(), 1);
    `checkd(b.q[0].rand_mode(), 1);
    `checkd(b.q[1].rand_mode(), 0);
    `checkd(d_changes(1), 0);
    `checkd(d_changes(2), 1);
    `checkd(q_changes(0), 1);
    `checkd(q_changes(2), 0);
    // An element turned off, then on again
    b.d[2].rand_mode(0);
    `checkd(d_changes(2), 0);
    b.d[2].rand_mode(1);
    `checkd(d_changes(2), 1);
    `checkd(d_changes(0), 0);

    // Array of handles: only the mode of the handle changes
    b.h.rand_mode(0);
    b.h[1].rand_mode(1);
    `checkd(b.h[0].rand_mode(), 0);
    `checkd(b.h[1].rand_mode(), 1);
    `checkd(h_changes(0), 0);
    `checkd(h_changes(1), 1);

    // Whole object off, then one element on; the argument is evaluated once
    b = new;
    b.rand_mode(0);
    calls = 0;
    b.f[0].rand_mode(on_arg());
    `checkd(calls, 1);
    `checkd(b.f[0].rand_mode(), 1);
    `checkd(b.f[1].rand_mode(), 0);
    `checkd(b.d[0].rand_mode(), 0);
    `checkd(f_changes(0), 1);
    `checkd(f_changes(1), 0);
    `checkd(d_changes(0), 0);
    // The object is evaluated once
    calls = 0;
    get_b().f[2].rand_mode(1);
    `checkd(calls, 1);
    `checkd(b.f[1].rand_mode(), 0);
    `checkd(b.f[2].rand_mode(), 1);

    // From a method of the class
    b = new;
    b.self_off_on();
    `checkd(b.f[0].rand_mode(), 0);
    `checkd(b.f[2].rand_mode(), 1);
    `checkd(f_changes(0), 0);
    `checkd(f_changes(2), 1);

    // The index is evaluated before the modes are read
    b = new;
    b.f[index_fn()].rand_mode(1);
    `checkd(b.f[0].rand_mode(), 0);
    `checkd(b.f[1].rand_mode(), 1);

    e = new;
    e.f[1].rand_mode(0);
    e.f[1].rand_mode(1);
    `checkd(e.f[0].rand_mode(), 1);
    `checkd(e.f[1].rand_mode(), 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
