// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element of an array of class handles whose rand_mode() is off is inactive (IEEE 1800-2023
// 18.8): its object, and the objects it holds, keep their values, also where a constraint of
// the object randomized reads their fields, and also for an array of a member object whose
// objects are merged into the solve by their own class, as a register's in a register model,
// which an inactive element's object then is not, and through rand handles of the element's own
// class, one or two deep, or of a class holding one back, and the elements of its arrays and of
// a held object's; on again, they are randomized again

class Fld;
  rand bit [63:0] value;
  int unsigned m_size;
  constraint valid_c {value < (64'h1 << m_size);}
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Reg;
  rand Fld f;
  function new(int unsigned size);
    f = new(size);
  endfunction
endclass

// Top-level array, read by the holder's constraint
class TopHolder;
  rand Reg r[4];
  constraint c {foreach (r[i]) soft r[i].f.value > 3;}
  function new();
    foreach (r[i]) r[i] = new(16);
  endfunction
endclass

class RegBase;
  int dummy;
endclass

// Merged into solves by its own class, as it extends a class another class of which declares
// rand class handles
class MReg extends RegBase;
  rand Fld f;
  function new(int unsigned size);
    f = new(size);
  endfunction
endclass

// Its field f read by no constraint but its own
class MRegG extends RegBase;
  rand bit [7:0] g;
  rand Fld f;
  function new(int unsigned size);
    f = new(size);
  endfunction
endclass

class Blk;
  rand MReg cfg[4];  // Read by the holder's constraint
  rand MRegG mix[4];  // Only the elements' g read by the holder's constraint
  rand MReg ro[4];  // Only element 0 read by the holder's constraint
  function new();
    foreach (cfg[i]) cfg[i] = new(16);
    foreach (mix[i]) mix[i] = new(16);
    foreach (ro[i]) ro[i] = new(16);
  endfunction
endclass

class NestHolder;
  rand Blk b;
  constraint c {
    foreach (b.cfg[i]) soft b.cfg[i].f.value > 3;
    foreach (b.mix[i]) b.mix[i].g < 8'd100;
    soft b.ro[0].f.value > 3;
  }
  function new();
    b = new;
  endfunction
endclass

// Objects reaching objects of their own class
class Node;
  rand bit [7:0] v;
  rand Node next;
endclass

class NodeHolder;
  rand Node n[3];
  constraint c {
    foreach (n[i]) {
      if (n[i] != null && n[i].next != null) n[i].next.v > 10;
      if (n[i] != null && n[i].next != null && n[i].next.next != null) n[i].next.next.v > 10;
    }
  }
  function new();
    foreach (n[i]) begin
      n[i] = new;
      n[i].next = new;
      n[i].next.next = new;
    end
  endfunction
endclass

// And through an object of another class
typedef class Back;

class Fore;
  rand bit [7:0] x;
  rand Back b;
endclass

class Back;
  rand bit [7:0] y;
  rand Fore a;
endclass

class CycleHolder;
  rand Fore n[3];
  constraint c {
    foreach (n[i]) {
      if (n[i] != null && n[i].b != null && n[i].b.a != null) n[i].b.a.x > 10;
    }
  }
  function new();
    foreach (n[i]) begin
      n[i] = new;
      n[i].b = new;
      n[i].b.a = new;
    end
  endfunction
endclass

// Arrays of an element's object and of an object it holds
class Leaf;
  rand bit [7:0] arr[2];
endclass

class Item;
  rand bit [7:0] own[3];
  rand Leaf f;
  function new();
    f = new;
  endfunction
endclass

class ArrayHolder;
  rand Item r[3];
  constraint c {
    foreach (r[i]) {
      foreach (r[i].own[j]) r[i].own[j] > 10;
      foreach (r[i].f.arr[j]) r[i].f.arr[j] > 10;
    }
  }
  function new();
    foreach (r[i]) r[i] = new;
  endfunction
endclass

module t;
  initial begin
    TopHolder top;
    NestHolder nest;
    NodeHolder nodes;
    CycleHolder cycle;
    ArrayHolder arrays;
    bit [63:0] last1, last_cfg1, last_ro1;
    int res;
    int moved;
    top = new;
    nest = new;
    // Off before the first call, so the solver never sees the fields of nest's ro[2]
    top.r[2].rand_mode(0);
    nest.b.cfg[2].rand_mode(0);
    nest.b.mix[2].rand_mode(0);
    nest.b.ro[2].rand_mode(0);
    top.r[2].f.value = 64'd1234;
    nest.b.cfg[2].f.value = 64'd2345;
    nest.b.mix[2].g = 8'd50;
    nest.b.mix[2].f.value = 64'd4567;
    nest.b.ro[2].f.value = 64'd3456;
    moved = 0;
    repeat (10) begin
      last1 = top.r[1].f.value;
      last_cfg1 = nest.b.cfg[1].f.value;
      last_ro1 = nest.b.ro[1].f.value;
      res = top.randomize();
      `checkd(res, 1);
      res = nest.randomize();
      `checkd(res, 1);
      `checkd(top.r[2].f.value, 64'd1234);
      `checkd(nest.b.cfg[2].f.value, 64'd2345);
      `checkd(nest.b.ro[2].f.value, 64'd3456);
      `checkd(nest.b.mix[2].g, 8'd50);
      `checkd(nest.b.mix[2].f.value, 64'd4567);
      `checkd(nest.b.mix[1].g < 8'd100 && nest.b.mix[1].f.value < 64'h10000, 1'b1);
      `checkd(top.r[1].f.value < 64'h10000 && top.r[1].f.value > 3, 1'b1);
      `checkd(nest.b.cfg[1].f.value < 64'h10000 && nest.b.cfg[1].f.value > 3, 1'b1);
      `checkd(nest.b.ro[1].f.value < 64'h10000, 1'b1);
      if (top.r[1].f.value != last1 && nest.b.cfg[1].f.value != last_cfg1
          && nest.b.ro[1].f.value != last_ro1) begin
        ++moved;
      end
    end
    `checkd(moved > 5, 1'b1);
    // On again: randomized again, within their own constraints
    top.r[2].rand_mode(1);
    nest.b.cfg[2].rand_mode(1);
    nest.b.mix[2].rand_mode(1);
    nest.b.ro[2].rand_mode(1);
    moved = 0;
    repeat (10) begin
      res = top.randomize();
      `checkd(res, 1);
      res = nest.randomize();
      `checkd(res, 1);
      `checkd(top.r[2].f.value < 64'h10000 && top.r[2].f.value > 3, 1'b1);
      `checkd(nest.b.cfg[2].f.value < 64'h10000 && nest.b.cfg[2].f.value > 3, 1'b1);
      `checkd(nest.b.ro[2].f.value < 64'h10000, 1'b1);
      `checkd(nest.b.mix[2].g < 8'd100 && nest.b.mix[2].f.value < 64'h10000, 1'b1);
      if (top.r[2].f.value != 64'd1234 && nest.b.cfg[2].f.value != 64'd2345
          && nest.b.ro[2].f.value != 64'd3456 && nest.b.mix[2].f.value != 64'd4567) begin
        ++moved;
      end
    end
    `checkd(moved > 5, 1'b1);
    // Through handles of the element's own class, and of another class holding one back
    nodes = new;
    cycle = new;
    foreach (nodes.n[i]) begin
      nodes.n[i].next.v = 50;
      nodes.n[i].next.next.v = 60;
    end
    foreach (cycle.n[i]) cycle.n[i].b.a.x = 70;
    nodes.n[1].rand_mode(0);
    cycle.n[1].rand_mode(0);
    moved = 0;
    repeat (10) begin
      res = nodes.randomize();
      `checkd(res, 1);
      res = cycle.randomize();
      `checkd(res, 1);
      `checkd(nodes.n[1].next.v, 8'd50);
      `checkd(nodes.n[1].next.next.v, 8'd60);
      `checkd(cycle.n[1].b.a.x, 8'd70);
      `checkd(nodes.n[0].next.v > 10 && nodes.n[0].next.next.v > 10, 1'b1);
      `checkd(cycle.n[0].b.a.x > 10, 1'b1);
      if (nodes.n[0].next.v != 50 && nodes.n[0].next.next.v != 60 && cycle.n[0].b.a.x != 70) begin
        ++moved;
      end
    end
    `checkd(moved > 5, 1'b1);
    // The elements of the arrays of an inactive element's object, and of an object it holds
    arrays = new;
    foreach (arrays.r[i]) begin
      foreach (arrays.r[i].own[j]) arrays.r[i].own[j] = 8'd40 + 8'(j);
      foreach (arrays.r[i].f.arr[j]) arrays.r[i].f.arr[j] = 8'd50 + 8'(j);
    end
    arrays.r[1].rand_mode(0);
    moved = 0;
    repeat (10) begin
      res = arrays.randomize();
      `checkd(res, 1);
      foreach (arrays.r[1].own[j]) `checkd(arrays.r[1].own[j], 8'd40 + 8'(j));
      foreach (arrays.r[1].f.arr[j]) `checkd(arrays.r[1].f.arr[j], 8'd50 + 8'(j));
      `checkd(arrays.r[0].own[0] > 10 && arrays.r[0].f.arr[0] > 10, 1'b1);
      if (arrays.r[0].own[0] != 8'd40 && arrays.r[0].f.arr[1] != 8'd51) ++moved;
    end
    `checkd(moved > 5, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
