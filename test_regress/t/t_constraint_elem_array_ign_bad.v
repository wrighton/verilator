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

// Of an array of more dimensions, also its objects' items on the fields of their member objects
// while a rand_mode() of their members applies
class RmInner;
  rand bit [7:0] g;
  constraint c_g {g < 8'd100;}
endclass

class RmElem;
  rand bit [7:0] v;
  rand RmInner m;
  constraint c_m {m.g > 8'd2;}
  function new();
    m = new;
  endfunction
endclass

class RmHolder;
  rand RmElem a[][2];
  constraint c_h {foreach (a[i, j]) a[i][j].m.g > 8'd8;}
endclass

class RmVals;
  rand bit [7:0] v;
  rand bit [7:0] vals[2];
endclass

class RmValsElem;
  rand RmVals m;
  constraint c_m {m.v > 8'd2;}
  constraint c_vals {m.vals[0] > 8'd1;}
  function new();
    m = new;
  endfunction
endclass

class RmValsHolder;
  rand RmValsElem a[][2:1];
  constraint c_h {foreach (a[i, j]) a[i][j].m.v > 8'd8;}
endclass

// Of objects solved by their own class, with a constraint of a derived class
class DispSub;
  rand bit [7:0] g;
  constraint c_g {g < 8'd20;}
endclass

class DispItem;
  rand bit [7:0] v;
  rand DispSub m;
  constraint c_v {v != m.g;}
  function new();
    m = new;
  endfunction
endclass

class DispDer extends DispItem;
  constraint c_d {m.g > 8'd3;}
endclass

class DispHolder;
  rand DispItem a[][3:1];
  constraint c_h {foreach (a[i, j]) a[i][j].v > 8'd100;}
endclass

// Of objects whose member objects are solved by their own class, with a constraint of a
// class derived from theirs
class MergedSub;
  rand bit [7:0] g;
  constraint c_g {g < 8'd20;}
endclass

class MergedSubDer extends MergedSub;
  constraint c_d {g > 8'd2;}
endclass

class MergedItem;
  rand bit [7:0] v;
  rand MergedSub m;
  constraint c_v {v != m.g;}
  function new();
    m = new;
  endfunction
endclass

class MergedHolder;
  rand MergedItem a[2][1:2];
  constraint c_h {foreach (a[i, j]) a[i][j].v > 8'd100;}
endclass

// The mode of one field: the items reading it, and not the others
class RmLeafInner;
  rand bit [7:0] g;
  rand bit [7:0] h;
  constraint c_gi {g < 8'd250;}
endclass

class RmLeafElem;
  rand RmLeafInner m;
  constraint c_g {m.g > 8'd2;}
  constraint c_h {m.h > 8'd2;}
  function new();
    m = new;
  endfunction
endclass

class RmLeafHolder;
  rand RmLeafElem a[][1:2];
  constraint c_h {foreach (a[i, j]) a[i][j].m.g + a[i][j].m.h > 8'd8;}
endclass

module t;
  initial begin
    automatic Holder h = new;
    automatic WholeHolder wh = new;
    automatic RmHolder rh = new;
    automatic RmValsHolder rvh = new;
    automatic RmLeafHolder rlh = new;
    automatic DispHolder dh = new;
    automatic MergedHolder mh = new;
    int randomize_result;
    randomize_result = h.randomize();
    randomize_result = wh.randomize();
    rh.a = new[1];
    foreach (rh.a[i, j]) rh.a[i][j] = new;
    rh.a[0][0].v.rand_mode(0);
    randomize_result = rh.randomize();
    // Also of one element of a member object's array
    rvh.a = new[1];
    foreach (rvh.a[i, j]) rvh.a[i][j] = new;
    rvh.a[0][2].m.vals[1].rand_mode(0);
    randomize_result = rvh.randomize();
    rlh.a = new[1];
    foreach (rlh.a[i, j]) rlh.a[i][j] = new;
    rlh.a[0][1].m.g.rand_mode(0);
    randomize_result = rlh.randomize();
    foreach (mh.a[i, j]) mh.a[i][j] = new;
    randomize_result = mh.randomize();
    dh.a = new[1];
    foreach (dh.a[i, j]) dh.a[i][j] = new;
    randomize_result = dh.randomize();
    // Inline constraints reading such an array as a whole: likewise
    randomize_result = wh.randomize() with {
      unique {ar[1].vals};
      ar[2].vals.sum() with (int'(item)) < 8;
      ar[1].vals[1] < 7'd5;
    };
    $finish;
  end
endmodule
