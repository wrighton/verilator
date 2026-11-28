// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An array of rand objects referenced by the constraints of its container: the objects'
// own constraints are solved together with the container's (IEEE 1800-2023 18.5.8), for
// the objects the array holds at each randomize()

class ItemBase;
  rand bit [14:0] u;
  rand bit [6:0] p;
  constraint c_u {u < lim();}
  constraint c_p {p < 7'd10;}  // Overridden
  function bit [14:0] lim();
    return 15'd1000;
  endfunction
endclass

class Cfg;
  bit [6:0] max = 7'd110;
endclass

class Sub;
  rand bit [4:0] x;
  constraint c_x {x != 5'd3;}
endclass

class Item extends ItemBase;
  rand bit [6:0] v;
  rand Sub s;
  rand bit [3:0] arr[3];
  bit [6:0] odds[$];  // Not rand
  bit [6:0] bad[$] = '{7'd17, 7'd19, 7'd21};  // Not rand
  Cfg cfg = new;  // Not rand
  constraint c_odd {v inside {odds};}
  constraint c_cfg {v < cfg.max;}
  constraint c_bad {foreach (bad[i]) v != bad[i];}
  constraint c_empty {}
  constraint c_p {p < 7'd100;}
  constraint c_forms {
    v dist {[0 : 63] := 1, [64 : 127] := 1};
    unique {v, p};
    solve v before p;
  }
  // Not solved with the container's constraints: the array and the object are not
  // variables of its solver
  /* verilator lint_off CONSTRAINTIGN */
  constraint c_arr {foreach (arr[i]) arr[i] < 4'd3;}
  /* verilator lint_on CONSTRAINTIGN */
  constraint c_sub {s.x < 5'd4;}
  function new();
    s = new;
    for (int i = 1; i < 128; i += 2) odds.push_back(7'(i));
  endfunction
endclass

class Dyn;
  rand Item a[];
  rand bit [6:0] w;
  constraint c_g {
    foreach (a[i]) a[i].v > 7'd16;
    w == a[0].v;
  }
  function new(int n);
    a = new[n];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class Que;
  rand Item q[$];
  constraint c_g {foreach (q[i]) q[i].v < 7'd40;}
endclass

// Reallocates the array before each randomize()
class Realloc extends Dyn;
  int n;
  function new();
    super.new(1);
  endfunction
  function void pre_randomize();
    a = new[n];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Array declared in the base class, constrained in two derived ones
class ArrBase;
  rand Item a[];
endclass

class ArrDerived extends ArrBase;
  constraint c_d {foreach (a[i]) a[i].v != 7'd17;}
endclass

class ArrDerived2 extends ArrBase;
  constraint c_d2 {foreach (a[i]) a[i].v != 7'd19;}
endclass

// Arrays with null elements, and an object of a derived class, whose element class
// constraints apply
class Ided;
  rand bit [14:0] x;
  int id;
  constraint c_x {x == 15'(id + 91);}
  function new(int i);
    id = i;
  endfunction
endclass

class IdedDerived extends Ided;
  rand bit [6:0] w;
  function new(int i);
    super.new(i);
  endfunction
endclass

class Mixed;
  rand Ided q[$];
  rand Ided d[];
  constraint c_first {
    q[0].x == 15'd91;
    d[0].x == 15'd91;
  }
endclass

// An element class whose constraints a derived class overrides, and one whose constraint
// mode is set for an object: the objects' constraints are not solved with the container's
class Ov;
  rand bit [6:0] v;
  constraint c {v < 7'd50;}
endclass

class DOv extends Ov;
  constraint c {v > 7'd40;}
endclass

class Cm;
  rand bit [6:0] v;
  constraint c {v < 7'd50;}
endclass

class Holders;
  rand Ov ovs[$];
  rand Cm cms[$];
  constraint c_g {
    foreach (ovs[i]) ovs[i].v > 7'd60;
    foreach (cms[i]) cms[i].v > 7'd60;
  }
endclass

// A null check of elements, which is of state, guarding a foreach body
class Pair;
  rand bit [6:0] x;
  rand bit [6:0] y;
endclass

class Guarded;
  rand Pair ps[$];
  constraint c_g {
    foreach (ps[i]) {
      if (ps[i] != null) {
        ps[i].x dist {[0 : 9] := 1, [100 : 109] := 1};
        unique {ps[i].x, ps[i].y};
        solve ps[i].x before ps[i].y;
      }
    }
  }
endclass

// A comparison of a handle selected by a random index is not one of state
class RandIndexed;
  rand Pair ps[$];
  rand int k;
  constraint c_k {
    ps.size() == 4;
    k >= 0;
    k < ps.size();
    ps[k] != null;
  }
endclass

// Of an element constraint, the items on the element's scalar members are solved, and those
// on its rand array members, not solver variables of the elements, are not
class MixedItems;
  rand bit [6:0] v;
  rand bit [6:0] arr[2];
  /* verilator lint_off CONSTRAINTIGN */
  constraint ec {
    v < 7'd5;
    arr[0] < 7'd5;
    v < arr[1];
    if (v > 7'd1) {arr[1] > 7'd2;}
  }
  /* verilator lint_on CONSTRAINTIGN */
  /* verilator lint_off CONSTRAINTIGN */
  constraint ac {arr[0] > 7'd1;}
  /* verilator lint_on CONSTRAINTIGN */
endclass

class MixedHolder;
  rand MixedItems ms[];
  constraint c_g {foreach (ms[i]) ms[i].v != 7'd3;}
endclass

// Below an if, an implication or a foreach whose condition or header reads no such member, or
// a foreach over a fixed-size one, only the items on one are ignored
class NestedItems;
  rand bit [6:0] v;
  rand bit [6:0] w;
  rand bit [6:0] arr[2];
  rand bit [6:0] m2[2][2];
  /* verilator lint_off CONSTRAINTIGN */
  constraint ec {
    if (v > 7'd2) {
      w != 7'd3;
      arr[1] == 7'd1;
    }
    v < 7'd10 -> {
      w < 7'd50;
      arr[0] == 7'd2;
    }
    if (v == 7'd99) {arr[0] == 7'd1;}
    else {
      w > 7'd4;
    }
    foreach (arr[i]) arr[i] < 7'd100;
    if (arr[0] > 7'd5) {w == 7'd7;}
    foreach (arr[i]) {
      w != 7'd10 + 7'(i);
      arr[i] < 7'd90;
    }
    foreach (m2[i, j]) v != 7'd4 + 7'(i + j);
  }
  /* verilator lint_on CONSTRAINTIGN */
endclass

class NestedHolder;
  rand NestedItems ns[];
  constraint c_g {foreach (ns[i]) ns[i].v inside {[3 : 9]};}
endclass

module t;
  task automatic check_items(Item items[$], int above, int below);
    foreach (items[i]) begin
      `checkd(items[i].v[0], 1'b1);
      `checkd(items[i].v < 7'd110, 1'b1);
      `checkd(items[i].v inside {7'd17, 7'd19, 7'd21}, 1'b0);
      `checkd(int'(items[i].v) > above, 1'b1);
      `checkd(int'(items[i].v) < below, 1'b1);
      `checkd(items[i].u < 15'd1000, 1'b1);
      `checkd(items[i].p < 7'd100, 1'b1);
      `checkd(items[i].p != items[i].v, 1'b1);
    end
  endtask

  task automatic test_dyn;
    Dyn d = new(3);
    int randomize_result;
    int overridden = 0;
    repeat (20) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(d.w, d.a[0].v);
      if (d.a[0].p >= 7'd10) ++overridden;
    end
    `checkd(overridden > 0, 1'b1);
    // randomize() with, first on a new object: the objects' constraints still apply
    d = new(2);
    repeat (20) begin
      randomize_result = d.randomize() with {a[1].v < 7'd24;};
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(d.a[1].v < 7'd24, 1'b1);
    end
  endtask

  task automatic test_queue;
    Que qu = new;
    int randomize_result;
    for (int n = 0; n < 4; ++n) begin
      Item it = new;
      // Also randomized on its own, with the constraints of its member object
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.v[0], 1'b1);
      `checkd(it.s.x != 5'd3, 1'b1);
      qu.q.push_back(it);
      repeat (5) begin
        randomize_result = qu.randomize();
        `checkd(randomize_result, 1);
        `checkd(qu.q.size(), n + 1);
        check_items(qu.q, 0, 40);
      end
    end
  endtask

  task automatic test_realloc;
    Realloc r = new;
    int randomize_result;
    for (int n = 1; n < 6; ++n) begin
      r.n = (n * 3) % 5 + 1;  // Grows and shrinks
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.a.size(), (n * 3) % 5 + 1);
      check_items(r.a, 16, 128);
    end
  endtask

  task automatic test_removed;
    // Objects removed from or replaced in the array are left alone
    Dyn d = new(4);
    Item removed;
    Item replaced;
    int randomize_result;
    randomize_result = d.randomize();
    `checkd(randomize_result, 1);
    removed = d.a[3];
    replaced = d.a[1];
    removed.v = 7'd2;
    replaced.v = 7'd4;
    d.a = new[3] (d.a);
    d.a[1] = new;
    repeat (10) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(removed.v, 7'd2);
      `checkd(replaced.v, 7'd4);
    end
  endtask

  task automatic test_inherited;
    ArrDerived ad = new;
    ArrDerived2 ad2 = new;
    int randomize_result;
    ad.a = new[2];
    foreach (ad.a[i]) ad.a[i] = new;
    ad2.a = new[2];
    foreach (ad2.a[i]) ad2.a[i] = new;
    repeat (20) begin
      randomize_result = ad.randomize();
      `checkd(randomize_result, 1);
      check_items(ad.a, 0, 128);
      `checkd(ad.a[0].v != 7'd17, 1'b1);
      randomize_result = ad2.randomize();
      `checkd(randomize_result, 1);
      check_items(ad2.a, 0, 128);
      `checkd(ad2.a[0].v != 7'd19, 1'b1);
    end
  endtask

  task automatic check_ided(Ided items[$]);
    foreach (items[i]) if (items[i] != null) `checkd(items[i].x, 15'(items[i].id + 91));
  endtask

  task automatic test_mixed;
    Mixed m = new;
    Ided item;
    IdedDerived derived;
    int randomize_result;
    for (int i = 0; i < 6; ++i) begin
      item = null;
      if (i % 3 != 2) item = new(i);
      m.q.push_back(item);
    end
    m.d = new[6];
    foreach (m.d[i]) if (i != 4) m.d[i] = new(i + 10);
    m.d[0].id = 0;
    for (int i = 0; i < 8; ++i) begin
      // Replaced, set to null and back, and appended between calls
      item = new(i + 20);
      m.q[1] = item;
      derived = new(i + 40);
      m.q[3] = derived;
      if (i % 2 == 0) begin
        m.d[2] = null;
      end else begin
        item = new(i + 30);
        m.d[2] = item;
      end
      if (i % 4 == 0) begin
        item = new(i + 50);
        m.q.push_back(item);
      end
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      check_ided(m.q);
      check_ided(m.d);
    end
  endtask

  task automatic test_per_object;
    Holders h = new;
    Ov ov = new;
    DOv dov = new;
    Cm cm = new;
    int randomize_result;
    h.ovs.push_back(ov);
    h.ovs.push_back(dov);
    h.cms.push_back(cm);
    cm.c.constraint_mode(0);
    repeat (10) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.ovs[i]) `checkd(h.ovs[i].v > 60, 1'b1);
      `checkd(h.cms[0].v > 60, 1'b1);
    end
  endtask

  task automatic test_guarded;
    Guarded g = new;
    Pair p;
    int low = 0;
    int high = 0;
    int randomize_result;
    for (int i = 0; i < 4; ++i) begin
      p = null;
      if (i != 2) p = new;
      g.ps.push_back(p);
    end
    repeat (40) begin
      randomize_result = g.randomize();
      `checkd(randomize_result, 1);
      foreach (g.ps[i]) begin
        if (g.ps[i] != null) begin
          `checkd(g.ps[i].x inside {[0 : 9], [100 : 109]}, 1'b1);
          `checkd(g.ps[i].x != g.ps[i].y, 1'b1);
          if (g.ps[i].x < 10) ++low;
          else ++high;
        end
      end
    end
    `checkd(low > 0 && high > 0, 1'b1);
  endtask

  // The solver is given the comparison, so no call returns a null element
  task automatic test_rand_indexed;
    RandIndexed r = new;
    Pair p;
    int randomize_result;
    for (int i = 0; i < 4; ++i) begin
      p = null;
      if (i % 2 != 0) p = new;
      r.ps.push_back(p);
    end
    repeat (40) begin
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.ps[r.k] != null, 1'b1);
    end
  endtask

  task automatic test_mixed_items;
    MixedHolder h = new;
    int randomize_result;
    h.ms = new[3];
    foreach (h.ms[i]) h.ms[i] = new;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.ms[i]) `checkd(h.ms[i].v < 7'd5 && h.ms[i].v != 7'd3, 1'b1);
    end
  endtask

  task automatic test_nested_items;
    NestedHolder h = new;
    int randomize_result;
    h.ns = new[3];
    foreach (h.ns[i]) h.ns[i] = new;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.ns[i]) `checkd(h.ns[i].w != 7'd3 && h.ns[i].w < 7'd50 && h.ns[i].w > 7'd4, 1'b1);
      foreach (h.ns[i]) `checkd(h.ns[i].w != 7'd10 && h.ns[i].w != 7'd11, 1'b1);
      foreach (h.ns[i]) `checkd(h.ns[i].v inside {7'd3, [7'd7 : 7'd9]}, 1'b1);
    end
  endtask

  initial begin
    test_mixed_items();
    test_nested_items();
    test_guarded();
    test_rand_indexed();
    test_per_object();
    test_mixed();
    test_dyn();
    test_queue();
    test_realloc();
    test_removed();
    test_inherited();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
