// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An object that randomize() solves through a rand handle its constraints select through is
// one object of the call (IEEE 1800-2023 18.5.8): reached also through another rand handle, it
// is not randomized again, which would lose the constraints

class Leaf;
  rand bit [7:0] v;
endclass

class CbLeaf;
  rand bit [7:0] v;
  int pre_count;
  function void pre_randomize();
    ++pre_count;
  endfunction
endclass

class Base;
  rand bit [7:0] v;
endclass

class Derived extends Base;
  constraint c_d {v > 5;}
endclass

class Pair;
  rand Leaf a;
  rand Leaf b;
endclass

class CbPair;
  rand CbLeaf a;
  rand CbLeaf b;
endclass

class MixedPair;
  rand Base a;
  rand Derived b;
endclass

module t;
  initial begin
    automatic Leaf leaf = new;
    automatic Leaf other = new;
    automatic CbLeaf cb = new;
    automatic Derived derived = new;
    automatic Pair pair = new;
    automatic Pair apart = new;
    automatic CbPair cbPair = new;
    automatic MixedPair mixed = new;
    int randomize_result;
    int other_changes;
    bit [7:0] last_other;

    pair.a = leaf;
    pair.b = leaf;
    cbPair.a = cb;
    cbPair.b = cb;
    mixed.a = derived;
    mixed.b = derived;
    apart.a = leaf;
    apart.b = other;
    for (int i = 1; i <= 20; ++i) begin
      randomize_result = pair.randomize() with {a.v == 7;};
      `checkd(randomize_result, 1);
      `checkd(leaf.v, 7);
      randomize_result = cbPair.randomize() with {a.v == 3;};
      `checkd(randomize_result, 1);
      `checkd(cb.v, 3);
      `checkd(cb.pre_count, i);
      // The constraint of the object's class, seen also through the selected handle
      randomize_result = mixed.randomize() with {a.v < 10;};
      `checkd(randomize_result, 1);
      `checkd(derived.v > 5 && derived.v < 10, 1);
      // Another object through the other handle is randomized
      randomize_result = apart.randomize() with {a.v == 9;};
      `checkd(randomize_result, 1);
      `checkd(leaf.v, 9);
      if (other.v != last_other) ++other_changes;
      last_other = other.v;
    end
    `checkd(other_changes > 10, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
