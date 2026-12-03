// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Of the constraint items of the objects of a rand handle array that the containing class
// solves, one reading a rand object member is reported as ignored, but not one of a constraint
// cloned from the member's class, which the member's own randomize() solves

class Sub;
  rand bit [4:0] x;
  rand bit [4:0] arr[];
  constraint c_x {x inside {[5'd1 : 5'd2]};}
endclass

class Item;
  rand bit [6:0] v;
  rand Sub s;
  // Reads the member, so the class has the member's constraints cloned; a dynamic array of the
  // member is ignored where the containing class solves the objects, and reported
  constraint c_sub {s.arr[0] < 5'd4;}
  function new();
    s = new;
  endfunction
endclass

class Holder;
  rand Item a[3];
  constraint c_h {a[1].v == 7'd5;}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic Item it = new;
    void'(it.randomize());
    void'(h.randomize());
    $finish;
  end
endmodule
