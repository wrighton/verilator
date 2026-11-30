// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The solve of the containing object, which solves the objects of a rand handle array, does not
// have the fields of their member objects where they are of a class with a derived class
// declaring constraints (whose constraints are not cloned with those of the objects) or with a
// solve-before constraint, or where the array is not of fixed size, so it ignores the items of
// the objects' constraints that read them

class Item;
  rand bit [3:0] v;
  constraint c_v {v inside {[1 : 5]};}
endclass

class BigItem extends Item;
  constraint c_v {v inside {[10 : 15]};}
endclass

class Elem;
  rand bit [3:0] x;
  rand Item h;
  constraint c_x {x == h.v + 4'd1;}
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[2];
  constraint c {foreach (a[i]) a[i].x != 4'd12;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class OrderItem;
  rand bit [3:0] v;
  rand bit u;
  rand bit [3:0] arr[2];
  constraint c_order {
    solve u before v;
    u -> v == 0;
  }
endclass

class OrderElem;
  rand bit [3:0] x;
  rand OrderItem h;
  constraint c_x {x == h.v + 4'd2;}
  constraint c_if {if (h.u) x != 4'd5;}
  constraint c_each {foreach (h.arr[k]) x != h.arr[k];}
  function new;
    h = new;
  endfunction
endclass

class OrderHolder;
  rand OrderElem a[2];
  constraint c {foreach (a[i]) a[i].x != 4'd12;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class PlainItem;
  rand bit [3:0] v;
endclass

class DynElem;
  rand bit [3:0] x;
  rand PlainItem h;
  constraint c_x {x == h.v + 4'd3;}
  function new;
    h = new;
  endfunction
endclass

class DynHolder;
  rand DynElem a[];
  constraint c {foreach (a[i]) a[i].x != 4'd12;}
  function new;
    a = new[2];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic BigItem b = new;
    automatic OrderHolder oh = new;
    automatic DynHolder dh = new;
    int ok;
    h.a[1].h = b;
    ok = h.randomize();
    if (ok != 1) $stop;
    ok = oh.randomize();
    if (ok != 1) $stop;
    ok = dh.randomize();
    if (ok != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
