// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2024 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`define check_rand(cl, field, cond) \
begin \
  automatic longint prev_result; \
  automatic int ok; \
  if (!bit'(cl.randomize())) $stop; \
  prev_result = longint'(field); \
  if (!(cond)) $stop; \
  repeat(9) begin \
    longint result; \
    if (!bit'(cl.randomize())) $stop; \
    result = longint'(field); \
    if (!(cond)) $stop; \
    if (result != prev_result) ok = 1; \
    prev_result = result; \
  end \
  if (ok != 1) $stop; \
end

class Foo;
  rand int q[$];
  rand int q2[$][$];
  int x = 1;
  constraint c {
    q.size() == 15;
    q2.size() == 10;
  }
endclass

class Bar;
  rand int q[$];
  rand int min_size;
  rand int q2[$];
  constraint c {
    min_size > 2;
    q.size() >= min_size;
    q.size() < 10;
  };
  constraint c2 {
    q2.size() < 7;
  }
endclass

class Baz;
  rand Foo foo_arr[];
  constraint c_foo {
    foo_arr.size == 7;
  }
endclass

class DynSized;
  rand int d[];
  rand int q[$];
  rand bit [2:0] x;
  constraint c {
    d.size() == 4;
    q.size() == 3;
  }
endclass

class Bounded #(int N = 2);
  rand bit [4:0] bq[$:3];
  rand bit [4:0] pq[$:N * 2 + 1];
  bit en;
  constraint c_size {
    bq.size() inside {[2:9]};
    pq.size() > 5;
    en -> bq.size() == 6;
  }
endclass

class BoundedInline;
  rand bit [4:0] bq[$:3];
endclass

class BoundedHeld;
  rand BoundedInline h;
  constraint c_size {h.bq.size() inside {[1:6]};}
  function new();
    h = new;
  endfunction
endclass

class BoundedHolder;
  rand BoundedInline h;
  function new();
    h = new;
  endfunction
endclass

class WideBounded;
  rand int below[$:32'h7fff_fffe];
  rand int at[$:32'h7fff_ffff];
  rand int above[$:32'h8000_0001];
  rand int top[$:32'hffff_ffff];
  constraint c_size {
    below.size() == 3;
    at.size() == 2;
    above.size() == 4;
    top.size() == 1;
  }
endclass

module t;
  // randomize() with on objects never plainly randomized applies the class size constraints
  initial begin
    automatic Foo foo = new;
    automatic Foo foo_elem = new;
    automatic Bar bar = new;
    automatic DynSized dyn = new;
    if (foo.randomize() with { q.size() > 0; } != 1) $stop;
    if (foo.q.size() != 15) $stop;
    if (foo.q2.size() != 10) $stop;
    // Element constraint only in the with-block
    if (foo_elem.randomize() with { foreach (q[i]) q[i] inside {[1:4]}; } != 1) $stop;
    if (foo_elem.q.size() != 15) $stop;
    foreach (foo_elem.q[i]) if (foo_elem.q[i] < 1 || foo_elem.q[i] > 4) $stop;
    if (dyn.randomize() with { x == 5; } != 1) $stop;
    if (dyn.d.size() != 4 || dyn.q.size() != 3 || dyn.x != 5) $stop;
    // Elements added by the resize are randomized
    if (dyn.d.or() == 0 || dyn.q.or() == 0) $stop;
    repeat (10) begin
      if (bar.randomize() with { min_size == 5; } != 1) $stop;
      if (bar.min_size != 5) $stop;
      if (bar.q.size() < 5 || bar.q.size() > 9) $stop;
      if (bar.q2.size() > 6) $stop;
    end
  end

  initial begin
    automatic Foo foo = new;
    automatic Bar bar = new;
    automatic Baz baz = new;

    void'(foo.randomize());
    if (foo.q.size() != 15) $stop;
    if (foo.q2.size() != 10) $stop;

    `check_rand(bar, bar.q.size(), bar.q.size() > 2 && bar.q.size() < 10);
    `check_rand(bar, bar.q2.size(), bar.q2.size() < 7);

    baz.foo_arr = new[4];
    for (int i = 0; i < 4; i++) baz.foo_arr[i] = new;
    baz.foo_arr[2].x = 2;
    void'(baz.randomize());

    if (baz.foo_arr.size() != 7) $stop;
    for (int i = 0; i < 4; i++) if (baz.foo_arr[i] == null) $stop;
    for (int i = 4; i < 7; i++) if (baz.foo_arr[i] != null) $stop;
    if (baz.foo_arr[2].x != 2) $stop;
    `check_rand(baz, baz.foo_arr[1].q[5], 1'b1);

    // A bounded queue is never sized past its bound (IEEE 1800-2023 7.10.5)
    begin
      automatic Bounded#() b = new;
      automatic BoundedInline bi = new;
      int ok;
      int size;
      int seen[int];
      repeat (60) begin
        ok = b.randomize();
        `checkd(ok, 1);
        `checkd(b.bq.size() inside {[2:4]}, 1'b1);
        `checkd(b.pq.size(), 6);
        seen[b.bq.size()] = 1;
      end
      `checkd(seen.num(), 3);
      b.en = 1;
      size = b.bq.size();
      ok = b.randomize();
      `checkd(ok, 0);
      `checkd(b.bq.size(), size);
      seen.delete();
      repeat (60) begin
        ok = bi.randomize() with {bq.size() inside {[1:6]};};
        `checkd(ok, 1);
        `checkd(bi.bq.size() inside {[1:4]}, 1'b1);
        seen[bi.bq.size()] = 1;
      end
      `checkd(seen.num(), 4);
    end

    // Also a bounded queue of a member object
    begin
      automatic BoundedHeld bh = new;
      automatic BoundedHolder bo = new;
      int ok;
      int seen[int];
      repeat (60) begin
        ok = bh.randomize();
        `checkd(ok, 1);
        `checkd(bh.h.bq.size() inside {[1:4]}, 1'b1);
        seen[bh.h.bq.size()] = 1;
      end
      `checkd(seen.num(), 4);
      repeat (5) begin
        ok = bo.randomize() with {h.bq.size() == 5;};
        `checkd(ok, 0);
      end
    end

    // Bounds at and beyond the signed 32-bit boundary keep the sizes constrained
    begin
      automatic WideBounded w = new;
      int ok;
      ok = w.randomize();
      `checkd(ok, 1);
      `checkd(w.below.size(), 3);
      `checkd(w.at.size(), 2);
      `checkd(w.above.size(), 4);
      `checkd(w.top.size(), 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
