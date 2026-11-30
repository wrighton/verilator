// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of a rand handle array whose constraints read a rand static member are solved
// with the object holding them, though no constraint of it reads them; so are the constraints
// of the objects on the scalar fields of their rand member objects, and those of the member
// objects themselves, where the member objects are not null

class Item;
  rand bit [3:0] v;
  constraint c_v {v inside {[1 : 5]};}
endclass

class BigItem extends Item;
  constraint c_v {v inside {[10 : 15]};}
endclass

// A scalar field of a member object
class Elem;
  static rand bit [3:0] s;
  rand bit [3:0] x;
  rand Item h;
  bit [3:0] lo;
  bit [3:0] hi;
  constraint c_s {
    s >= lo;
    s <= hi;
  }
  constraint c_x {x == h.v + 4'd8;}
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Two levels down
class Leaf;
  rand bit [3:0] w;
  constraint c_w {w < 4'd4;}
endclass

class Mid;
  rand Leaf n;
  function new;
    n = new;
  endfunction
endclass

class DeepElem;
  static rand bit [3:0] s;
  rand Mid m;
  constraint c_s {s == m.n.w;}
  function new;
    m = new;
  endfunction
endclass

class DeepHolder;
  rand DeepElem a[2];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Guarded by the member object being not null
class GuardElem;
  static rand bit [3:0] s;
  rand Item h;
  constraint c_s {if (h != null) s == h.v;}
endclass

class GuardHolder;
  rand GuardElem a[3];
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  task automatic bounds(Elem e, bit [3:0] lo, bit [3:0] hi);
    e.lo = lo;
    e.hi = hi;
  endtask

  initial begin
    automatic Holder h = new;
    automatic DeepHolder hd = new;
    automatic GuardHolder hg = new;
    automatic BigItem big_item = new;
    automatic Item base_item = new;
    int ok;
    int seen;

    // Within the bounds of all the objects, each with its member object's field
    bounds(h.a[0], 4'd0, 4'd15);
    bounds(h.a[1], 4'd2, 4'd9);
    bounds(h.a[2], 4'd4, 4'd6);
    seen = 0;
    repeat (24) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(Elem::s >= 4 && Elem::s <= 6, 1);
      foreach (h.a[i]) begin
        `checkd(h.a[i].h.v inside {[1 : 5]}, 1);
        `checkd(h.a[i].x, h.a[i].h.v + 4'd8);
      end
      seen |= 1 << (Elem::s - 4);
    end
    `checkd(seen, 7);

    // Bounds that cannot all hold: fails, and keeps the values
    bounds(h.a[2], 4'd12, 4'd14);
    Elem::s = 4'd5;
    foreach (h.a[i]) begin
      h.a[i].x = 4'd7;
      h.a[i].h.v = 4'd0;
    end
    ok = h.randomize();
    `checkd(ok, 0);
    `checkd(Elem::s, 5);
    foreach (h.a[i]) begin
      `checkd(h.a[i].x, 7);
      `checkd(h.a[i].h.v, 0);
    end

    // A null member object whose field a constraint of its object reads: fails, and keeps the
    // values (IEEE 1800-2023 18.5.12)
    bounds(h.a[2], 4'd0, 4'd15);
    h.a[1].h = null;
    Elem::s = 4'd6;
    ok = h.randomize();
    `checkd(ok, 0);
    `checkd(Elem::s, 6);
    `checkd(h.a[0].x, 7);

    // Two levels down: one value for all the objects
    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(DeepElem::s < 4, 1);
      foreach (hd.a[i]) `checkd(hd.a[i].m.n.w, DeepElem::s);
    end

    // Member objects all null: no constraint on the static
    repeat (4) begin
      ok = hg.randomize();
      `checkd(ok, 1);
    end

    // Some null, the others of the base class or one overriding its constraint
    hg.a[1].h = big_item;
    repeat (8) begin
      ok = hg.randomize();
      `checkd(ok, 1);
      `checkd(GuardElem::s inside {[10 : 15]}, 1);
      `checkd(big_item.v, GuardElem::s);
    end
    hg.a[2].h = base_item;
    GuardElem::s = 4'd11;
    big_item.v = 4'd11;
    ok = hg.randomize();
    `checkd(ok, 0);
    `checkd(GuardElem::s, 11);
    `checkd(big_item.v, 11);
    hg.a[1].h = null;
    repeat (8) begin
      ok = hg.randomize();
      `checkd(ok, 1);
      `checkd(GuardElem::s inside {[1 : 5]}, 1);
      `checkd(base_item.v, GuardElem::s);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
