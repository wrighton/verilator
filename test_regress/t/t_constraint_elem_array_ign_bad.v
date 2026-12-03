// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The constraints of the objects of a rand handle array that the containing object solves are
// solved there, with those on fixed-size array members, but not their items on other array
// members, which are not randomized: reported, as they would silently not hold

class Leaf;
  rand bit [7:0] x;
  constraint c_x {x inside {[20 : 30]};}
endclass

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] w;
  rand bit [7:0] vals[3];
  rand bit [7:0] grid[2][3];
  rand bit [7:0] dq[$];
  rand Leaf e;
  // Value members only: solved, not reported
  constraint c_vw {v < w;}
  // On a fixed-size array: solved, not reported
  constraint c_vals {foreach (vals[i]) vals[i] < 10;}
  constraint c_dq {
    dq.size() == 2;
    foreach (dq[i]) dq[i] inside {[1 : 3]};
  }
  // Reading the array as a whole: not solved, reported
  constraint c_unique {unique {vals};}
  constraint c_sum {vals.sum() with (int'(item)) < 25;}
  constraint c_cross {v + vals[0] < 200;}
  // Reading a row of an array of more dimensions: not solved, reported; an element: solved
  constraint c_row {grid[1].sum() with (int'(item)) < 25;}
  constraint c_grid {grid[0][2] < 10;}
  function new();
    e = new;
  endfunction
endclass

class Holder;
  rand Elem arr[2];
  constraint c {foreach (arr[i]) arr[i].v < 100;}
  function new();
    foreach (arr[i]) arr[i] = new;
  endfunction
endclass

// The containing object's own constraints reading such an array as a whole, unique ones
// included: solved, not reported
class WholeElem;
  rand bit [6:0] vals[3:1];
endclass

class WholeHolder;
  rand WholeElem ar[1:2];
  constraint c_unique {unique {ar[1].vals};}
  constraint c_sum {ar[1].vals.sum() with (int'(item)) < 8;}
  constraint c_eq {ar[1].vals == ar[2].vals;}
  constraint c_cond {
    if (ar[2].vals.sum() with (int'(item)) > 3) ar[2].vals[1] < 7'd5;
  }
  constraint c_nested {
    if (ar[2].vals[1] > 0) {unique {ar[2].vals};}
  }
  constraint c_loop {
    foreach (ar[i]) {
      ar[i].vals.sum() with (int'(item)) < 30;
      ar[i].vals[3] > 0;
    }
  }
  // Of its elements: solved, not reported
  constraint c_elem {foreach (ar[i]) ar[i].vals[2] < 7'd20;}
  function new();
    foreach (ar[i]) ar[i] = new;
  endfunction
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic WholeHolder wh = new;
    int randomize_result;
    randomize_result = h.randomize();
    randomize_result = wh.randomize();
    // Inline constraints reading such an array as a whole: likewise
    randomize_result = wh.randomize() with {
      unique {ar[1].vals};
      ar[2].vals.sum() with (int'(item)) < 8;
      ar[1].vals[1] < 7'd5;
    };
    $finish;
  end
endmodule
