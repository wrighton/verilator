// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// The objects of a rand handle array that a constraint of the containing object references are
// solved by that object, which also randomizes their rand members that are objects or arrays
// (IEEE 1800-2023 18.5.8), the objects with their own constraints, solve-before included, as
// their rand_mode and that of their handles allow

class Leaf;
  rand bit [7:0] x;
  rand bit y;
  int pre_count;
  int post_count;
  constraint c_order {
    solve y before x;
    y -> x == 0;
  }
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

// Constrains its member object
class Mid;
  rand Leaf f;
  int pre_count;
  int post_count;
  constraint c_f {f.x < 8'd100;}
  function new();
    f = new;
  endfunction
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class Unsat;
  rand bit [3:0] u;
  constraint c_unsat {
    u > 4;
    u < 3;
  }
endclass

class UnsatElem;
  rand Unsat m;
  rand bit [3:0] w;
  function new();
    m = new;
  endfunction
endclass

// An object member that cannot be randomized fails the call
class UnsatHolder;
  rand UnsatElem arr[$];
  constraint c {foreach (arr[i]) arr[i].w < 8;}
  function new();
    UnsatElem el = new;
    arr.push_back(el);
  endfunction
endclass

// Set by the containing object's constraints
class Set;
  rand bit [7:0] x;
endclass

class Elem;
  rand Leaf e;
  rand Mid g;
  rand Set s;
  rand bit [3:0] w;
  rand bit [3:0] vals[2];
  rand bit [3:0] dq[$];
  rand bit [4:0] aa[int];
  // Read by constraints of the objects, which the solve of the containing object does not solve
  // on it: kept with its values, as before
  rand bit [7:0] cvals[];
  /* verilator lint_off CONSTRAINTIGN */
  constraint c_cvals {foreach (cvals[k]) cvals[k] < 10;}
  constraint c_cross {8'(w) + cvals[0] < 200;}
  /* verilator lint_on CONSTRAINTIGN */
  function new();
    e = new;
    g = new;
    s = new;
    dq = '{0, 0};
    aa[3] = 0;
    aa[-1] = 0;
    cvals = '{7, 5};
  endfunction
endclass

// Constrains only a value member of the objects
class Holder;
  rand Elem arr[$];
  constraint c {foreach (arr[i]) arr[i].w < 8;}
  function new();
    repeat (3) begin
      Elem el = new;
      arr.push_back(el);
    end
  endfunction
endclass

// Of dynamic and associative arrays
class DynHolder;
  rand Elem arr[];
  constraint c {foreach (arr[i]) arr[i].w < 8;}
  function new();
    arr = new[2];
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

class AssocHolder;
  rand Elem arr[int];
  constraint c {foreach (arr[i]) arr[i].w < 8;}
  function new();
    arr[-4] = new;
    arr[9] = new;
  endfunction
endclass

// The solve keeps the members of the objects it sets, by its constraints or inline ones
class SetHolder;
  rand Elem arr[2];
  rand bit [3:0] k;
  constraint c {
    foreach (arr[i]) {
      arr[i].w < 4'd8;
      arr[i].s.x == 8'd50;
    }
  }
  constraint c_bad {k > 4'd9 && k < 4'd4;}
  function new();
    foreach (arr[i]) arr[i] = new;
    c_bad.constraint_mode(0);
  endfunction
endclass

class WithHolder;
  rand Elem arr[2];
  rand bit [3:0] k;
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic UnsatHolder uh = new;
    automatic SetHolder sh = new;
    automatic WithHolder wh = new;
    int randomize_result;
    int e_ones, g_ones, x_changes, vals_changes, dq_changes, aa_changes;
    bit [7:0] x_prev;
    bit [7:0] last_x;
    bit [3:0] last_val, last_dq;
    bit [4:0] last_aa;

    h.arr[1].e = null;
    h.arr[2].vals.rand_mode(0);
    h.arr[2].vals[0] = 4'd9;
    repeat (40) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.arr[i]) begin
        `checkd(h.arr[i].w < 8, 1);
        if (h.arr[i].e != null && h.arr[i].e.y) `checkd(h.arr[i].e.x, 0);
        if (h.arr[i].g.f.y) `checkd(h.arr[i].g.f.x, 0);
        `checkd(h.arr[i].g.f.x < 100, 1);
        `checkd(h.arr[i].cvals[0], 7);
        `checkd(h.arr[i].cvals[1], 5);
        `checkd(h.arr[i].dq.size(), 2);
        `checkd(h.arr[i].aa.size(), 2);
      end
      `checkd(h.arr[2].vals[0], 9);
      e_ones += int'(h.arr[0].e.y);
      g_ones += int'(h.arr[0].g.f.y);
      if (h.arr[0].e.x != last_x) ++x_changes;
      if (h.arr[0].vals[0] != last_val) ++vals_changes;
      if (h.arr[0].dq[1] != last_dq) ++dq_changes;
      if (h.arr[2].aa[-1] != last_aa) ++aa_changes;
      last_x = h.arr[0].e.x;
      last_val = h.arr[0].vals[0];
      last_dq = h.arr[0].dq[1];
      last_aa = h.arr[2].aa[-1];
    end
    // Randomized, and y first: without the ordering y is 1 for one x value in 256
    `check_range(x_changes, 8, 40);
    `check_range(vals_changes, 8, 40);
    `check_range(dq_changes, 8, 40);
    `check_range(aa_changes, 8, 40);
    `check_range(e_ones, 8, 32);
    `check_range(g_ones, 8, 32);
    // The callbacks of the member objects, once each per call
    `checkd(h.arr[0].e.pre_count, 40);
    `checkd(h.arr[0].e.post_count, 40);
    `checkd(h.arr[0].g.pre_count, 40);
    `checkd(h.arr[0].g.post_count, 40);
    `checkd(h.arr[0].g.f.pre_count, 40);
    `checkd(h.arr[0].g.f.post_count, 40);

    // A failed solve leaves them
    h.arr[0].e.x = 8'd44;
    h.arr[0].vals[1] = 4'd3;
    randomize_result = h.randomize() with {arr[1].w > 4'd8;};
    `checkd(randomize_result, 0);
    `checkd(h.arr[0].e.x, 44);
    `checkd(h.arr[0].vals[1], 3);
    sh.c_bad.constraint_mode(1);
    sh.arr[1].e.x = 8'd45;
    sh.arr[1].vals[0] = 4'd6;
    randomize_result = sh.randomize();
    `checkd(randomize_result, 0);
    `checkd(sh.arr[1].e.x, 45);
    `checkd(sh.arr[1].vals[0], 6);
    sh.c_bad.constraint_mode(0);

    // Of an object whose handle has rand_mode off: kept
    h.arr[0].rand_mode(0);
    repeat (4) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.arr[0].e.x, 44);
      `checkd(h.arr[0].vals[1], 3);
    end
    h.arr[0].rand_mode(1);

    randomize_result = uh.randomize();
    `checkd(randomize_result, 0);

    // Of dynamic and associative arrays of handles
    begin
      automatic DynHolder dh = new;
      automatic AssocHolder ah = new;
      int dyn_changes, assoc_changes;
      bit [7:0] last_dyn, last_assoc;
      repeat (20) begin
        randomize_result = dh.randomize();
        `checkd(randomize_result, 1);
        randomize_result = ah.randomize();
        `checkd(randomize_result, 1);
        if (dh.arr[1].e.x != last_dyn) ++dyn_changes;
        if (ah.arr[9].g.f.x != last_assoc) ++assoc_changes;
        last_dyn = dh.arr[1].e.x;
        last_assoc = ah.arr[9].g.f.x;
      end
      `check_range(dyn_changes, 3, 20);
      `check_range(assoc_changes, 3, 20);
    end

    repeat (20) begin
      randomize_result = sh.randomize();
      `checkd(randomize_result, 1);
      foreach (sh.arr[i]) `checkd(sh.arr[i].s.x, 50);
      randomize_result = wh.randomize() with {arr[0].s.x == 8'd33;};
      `checkd(randomize_result, 1);
      `checkd(wh.arr[0].s.x, 33);
    end
    x_changes = 0;
    repeat (20) begin
      x_prev = sh.arr[1].g.f.x;
      // Inline constraints reading no member of an object, of a class whose constraints do
      randomize_result = sh.randomize() with {k == 4'd3;};
      `checkd(randomize_result, 1);
      `checkd(sh.k, 3);
      foreach (sh.arr[i]) `checkd(sh.arr[i].s.x, 50);
      if (sh.arr[1].g.f.x != x_prev) ++x_changes;
    end
    `checkd(x_changes > 3, 1);
    // Of a class whose constraints do not: after a successful solve
    x_changes = 0;
    repeat (20) begin
      x_prev = wh.arr[1].e.x;
      randomize_result = wh.randomize() with {k == 4'd5;};
      `checkd(randomize_result, 1);
      `checkd(wh.k, 5);
      if (wh.arr[1].e.x != x_prev) ++x_changes;
    end
    `checkd(x_changes > 3, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
