// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of a rand handle array that the constraints of the object holding them read are
// solved by its randomize(), with their constraints on the scalar fields of their rand member
// objects and those of the member objects themselves, though the holder's constraints read no
// field of a member object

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
  constraint c_x {x == h.v + 4'd8;}
  function new;
    h = new;
  endfunction
endclass

class Holder;
  rand Elem a[3];
  constraint c {foreach (a[i]) a[i].x != 4'd12;}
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
  rand bit [3:0] y;
  rand Mid m;
  constraint c_y {y == m.n.w + 4'd1;}
  function new;
    m = new;
  endfunction
endclass

class DeepHolder;
  rand DeepElem a[2];
  constraint c {foreach (a[i]) a[i].y > 4'd1;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Guarded by the member object being not null
class GuardElem;
  rand bit [3:0] y;
  rand Item h;
  constraint c_y {
    if (h != null) y == h.v;
    else y == 4'd0;
  }
endclass

class GuardHolder;
  rand GuardElem a[3];
  constraint c {foreach (a[i]) a[i].y < 4'd14;}
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// The field read with its rand_mode() off: kept, and the element's constraint holds with it
class ModeItem;
  rand bit [3:0] v;
endclass

class ModeElem;
  rand ModeItem i;
  rand bit [3:0] w;
  constraint c_w {w == i.v;}
  function new;
    i = new;
  endfunction
endclass

class ModeHolder;
  rand ModeElem e[2];
  constraint c {foreach (e[k]) e[k].w < 4'd9;}
  function new;
    foreach (e[k]) e[k] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic DeepHolder hd = new;
    automatic GuardHolder hg = new;
    automatic BigItem big_item = new;
    int ok;
    int seen;

    // The member objects' fields, as their objects' constraints and their own require
    seen = 0;
    repeat (24) begin
      ok = h.randomize();
      `checkd(ok, 1);
      foreach (h.a[i]) begin
        `checkd(h.a[i].h.v inside {[1 : 5]}, 1);
        `checkd(h.a[i].h.v != 4, 1);
        `checkd(h.a[i].x, h.a[i].h.v + 4'd8);
        seen |= 1 << h.a[i].h.v;
      end
    end
    `checkd(seen, 'b101110);

    // A null member object whose field a constraint of its object reads: fails, and keeps the
    // values (IEEE 1800-2023 18.5.12)
    h.a[1].h = null;
    h.a[0].x = 4'd3;
    ok = h.randomize();
    `checkd(ok, 0);
    `checkd(h.a[0].x, 3);

    // Two levels down
    repeat (8) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      foreach (hd.a[i]) begin
        `checkd(hd.a[i].m.n.w inside {[1 : 3]}, 1);
        `checkd(hd.a[i].y, hd.a[i].m.n.w + 4'd1);
      end
    end

    // Null, of the base class, and of a class overriding its constraint
    hg.a[0].h = new;
    hg.a[1].h = big_item;
    repeat (8) begin
      ok = hg.randomize();
      `checkd(ok, 1);
      `checkd(hg.a[0].h.v inside {[1 : 5]}, 1);
      `checkd(hg.a[0].y, hg.a[0].h.v);
      `checkd(big_item.v inside {[10 : 13]}, 1);
      `checkd(hg.a[1].y, big_item.v);
      `checkd(hg.a[2].y, 0);
    end

    // The holder's constraints and the member object's together cannot hold: fails, and
    // keeps the values
    big_item.v.rand_mode(0);
    big_item.v = 4'd14;
    hg.a[1].y = 4'd5;
    ok = hg.randomize();
    `checkd(ok, 0);
    `checkd(hg.a[1].y, 5);
    `checkd(big_item.v, 14);

    // rand_mode(0) of a member object's field that an element's constraint reads
    begin
      automatic ModeHolder mh = new;
      mh.e[0].i.v.rand_mode(0);
      mh.e[0].i.v = 4'd3;
      repeat (8) begin
        ok = mh.randomize();
        `checkd(ok, 1);
        `checkd(mh.e[0].i.v, 3);
        `checkd(mh.e[0].w, 3);
        `checkd(mh.e[1].w, mh.e[1].i.v);
        `checkd(mh.e[1].w < 9, 1);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
