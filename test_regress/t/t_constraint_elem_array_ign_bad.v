// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The constraints of the objects of a rand handle array that the containing object solves are
// solved there, but not their items on the objects' array members, which are not randomized:
// reported, as they would silently not hold

class Leaf;
  rand bit [7:0] x;
  constraint c_x {x inside {[20 : 30]};}
endclass

class Elem;
  rand bit [7:0] v;
  rand bit [7:0] w;
  rand bit [7:0] vals[3];
  rand bit [7:0] dq[$];
  rand Leaf e;
  // Value members only: solved, not reported
  constraint c_vw {v < w;}
  // Over a fixed-size array: its item only
  constraint c_vals {foreach (vals[i]) vals[i] < 10;}
  constraint c_dq {
    dq.size() == 2;
    foreach (dq[i]) dq[i] inside {[1 : 3]};
  }
  constraint c_cross {v + vals[0] < 200;}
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

module t;
  initial begin
    automatic Holder h = new;
    int randomize_result;
    randomize_result = h.randomize();
    $finish;
  end
endmodule
