// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of the member objects of the objects of arrays of class handles of a member
// object of the class randomized, whose class is merged into solves by its own class, as it
// extends a class another class of which declares rand class handles: they are solved with the
// constraints of the class randomized reading their fields (IEEE 1800-2023 18.5.9), as those
// of a scalar member are, through one or two member objects, for a fixed-size array of either
// direction and a dynamic array, with a null element, and by a derived class. And an object of
// such an array of a class with a derived class declaring constraints has its own class's
// constraints (18.5.2). A member object's constraint switched off by constraint_mode(0) does not
// constrain its field, and does again when switched on (18.9)

class Fld;
  rand bit [63:0] value;
  int unsigned m_size;
  constraint valid_c {value < (64'h1 << m_size);}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class RegBase;
  int dummy;
endclass

class Reg extends RegBase;
  rand Fld f;
  function new(int unsigned size);
    f = new(size);
  endfunction
endclass

class Blk;
  rand Reg arr[4];
  rand Reg dsc[3:0];
  rand Reg dyn[];
  rand Reg one;
  function new();
    foreach (arr[i]) arr[i] = new(8);
    foreach (dsc[i]) dsc[i] = new(6);
    dyn = new[3];
    foreach (dyn[i]) dyn[i] = new(5);
    dyn[1] = null;
    one = new(7);
  endfunction
endclass

class SoftHolder;
  rand Blk b;
  constraint c {
    foreach (b.arr[i]) soft b.arr[i].f.value > 3;
    foreach (b.dsc[i]) soft b.dsc[i].f.value > 3;
    foreach (b.dyn[i]) if (b.dyn[i] != null) soft b.dyn[i].f.value > 3;
    soft b.one.f.value > 3;
  }
  function new();
    b = new;
  endfunction
endclass

class DerivedHolder extends SoftHolder;
endclass

class HardHolder;
  rand Blk b;
  constraint c {
    foreach (b.arr[i]) b.arr[i].f.value > 100;
    foreach (b.dsc[i]) b.dsc[i].f.value > 30;
    b.one.f.value > 60;
  }
  function new();
    b = new;
  endfunction
endclass

class Mid;
  rand Blk b;
  function new();
    b = new;
  endfunction
endclass

class DeepHolder;
  rand Mid m;
  constraint c {foreach (m.b.arr[i]) m.b.arr[i].f.value > 100;}
  function new();
    m = new;
  endfunction
endclass

class Item;
  rand bit [7:0] v;
  constraint c {v < 8'd100;}
endclass

class ItemD extends Item;
  constraint d {v > 8'd50;}
endclass

class Bag;
  rand Item items[2];
  function new();
    ItemD itemd = new;
    items[0] = itemd;
    items[1] = new;
  endfunction
endclass

class BagHolder;
  rand Bag bag;
  constraint c {foreach (bag.items[i]) bag.items[i].v != 8'd77;}
  function new();
    bag = new;
  endfunction
endclass

module t;
  // Each field within its own range and within the holder's
  function automatic int bad(Blk b, bit [63:0] arrLo, bit [63:0] dscLo, bit [63:0] oneLo);
    int n = 0;
    foreach (b.arr[i]) if (b.arr[i].f.value >= 256 || b.arr[i].f.value <= arrLo) ++n;
    foreach (b.dsc[i]) if (b.dsc[i].f.value >= 64 || b.dsc[i].f.value <= dscLo) ++n;
    foreach (b.dyn[i]) if (b.dyn[i] != null && b.dyn[i].f.value >= 32) ++n;
    if (b.one.f.value >= 128 || b.one.f.value <= oneLo) ++n;
    return n;
  endfunction

  initial begin
    SoftHolder soft_h;
    DerivedHolder derived_h;
    HardHolder hard_h;
    DeepHolder deep_h;
    BagHolder bag_h;
    int res;
    int free;
    soft_h = new;
    derived_h = new;
    hard_h = new;
    deep_h = new;
    bag_h = new;
    repeat (20) begin
      res = soft_h.randomize();
      `checkd(res, 1);
      `checkd(bad(soft_h.b, 3, 3, 3), 0);
      res = derived_h.randomize();
      `checkd(res, 1);
      `checkd(bad(derived_h.b, 3, 3, 3), 0);
      res = hard_h.randomize();
      `checkd(res, 1);
      `checkd(bad(hard_h.b, 100, 30, 60), 0);
      res = deep_h.randomize();
      `checkd(res, 1);
      foreach (deep_h.m.b.arr[i]) begin
        `checkd(deep_h.m.b.arr[i].f.value > 100, 1'b1);
        `checkd(deep_h.m.b.arr[i].f.value < 256, 1'b1);
      end
      res = bag_h.randomize();
      `checkd(res, 1);
      `checkd(bag_h.bag.items[0].v > 8'd50 && bag_h.bag.items[0].v < 8'd100, 1'b1);
      `checkd(bag_h.bag.items[1].v < 8'd100, 1'b1);
    end
    soft_h.b.arr[0].f.valid_c.constraint_mode(0);
    free = 0;
    repeat (20) begin
      res = soft_h.randomize();
      `checkd(res, 1);
      if (soft_h.b.arr[0].f.value >= 256) ++free;
      `checkd(soft_h.b.arr[0].f.value > 3, 1'b1);
      `checkd(soft_h.b.arr[1].f.value < 256, 1'b1);
    end
    `checkd(free > 0, 1'b1);
    soft_h.b.arr[0].f.valid_c.constraint_mode(1);
    repeat (20) begin
      res = soft_h.randomize();
      `checkd(res, 1);
      `checkd(bad(soft_h.b, 3, 3, 3), 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
