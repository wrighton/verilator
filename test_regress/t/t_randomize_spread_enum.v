// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Spreading ties enum terms to values of their enum (IEEE 1800-2023 18.3), so the elements of
// arrays of enums, here and through a handle, come out uniform over the enum's values (18.4.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin \
  $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); \
  `stop; \
end while(0);
// verilog_format: on

typedef enum int {
  S0 = 0,
  S2 = 2,
  S5 = 5,
  S9 = 9,
  S200 = 200
} sparse_e;

class Leaf;
  rand sparse_e kinds[8];
endclass

// Totals of signed elements, each of an unsigned enum's values only by wrapping, so of none of
// the totals the elements reach unwrapped
typedef enum bit [15:0] {
  W0 = 16'hfff0,
  W1 = 16'hfffa
} wrap_e;

class Wrap;
  rand bit signed [7:0] fixed[4];
  rand bit signed [7:0] dyn[];
  rand wrap_e fixed_total;
  rand wrap_e dyn_total;
  constraint c_size {dyn.size() == 4;}
  constraint c_sum {
    fixed.sum() with (16'(item)) == fixed_total;
    dyn.sum() with (16'(item)) == dyn_total;
  }
endclass

class Item;
  rand sparse_e ty[16];
  rand sparse_e sc;
  rand Leaf leaf;
  rand bit [3:0] n;
  rand bit [7:0] b[16];
  rand bit [3:0] g;
  constraint c_idx {b[n] != 0;}
  // Keeps the solve off the sampler of small spaces, so each call spreads
  constraint c_g {soft g == 4'd3;}
  // These join the enums to the solve, each value about as likely as without them
  constraint c_ty {foreach (ty[i]) (ty[i] == S9) -> b[i] != 8'hff;}
  constraint c_kinds {foreach (leaf.kinds[i]) (leaf.kinds[i] == S9) -> b[i] != 8'hff;}
  // A range target, narrowed to the enum's values S2, S5 and S9
  constraint c_sc {
    sc inside {[S2 : S9]};
    (sc == S9) -> b[0] != 8'hff;
  }
  function new;
    leaf = new;
  endfunction
endclass

module t;
  initial begin
    automatic Item item = new;
    automatic Wrap wrap = new;
    automatic int ty_counts[sparse_e];
    automatic int kind_counts[sparse_e];
    automatic int sc_counts[sparse_e];
    automatic int ok;
    if ($test$plusargs("wrap")) begin
      wrap.srandom(1);
      repeat (20) begin
        ok = wrap.randomize();
        `checkd(ok, 1);
        `checkd(16'(wrap.fixed.sum() with (16'(item))), wrap.fixed_total);
        `checkd(16'(wrap.dyn.sum() with (16'(item))), wrap.dyn_total);
        `checkd(wrap.fixed_total inside {W0, W1} && wrap.dyn_total inside {W0, W1}, 1'b1);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
    item.srandom(1);
    repeat (50) begin
      ok = item.randomize();
      `checkd(ok, 1);
      `checkd(item.g, 4'd3);
      foreach (item.ty[i]) ty_counts[item.ty[i]]++;
      foreach (item.leaf.kinds[i]) kind_counts[item.leaf.kinds[i]]++;
      sc_counts[item.sc]++;
    end
    // 160 of each value expected of 800
    `checkd(ty_counts.num(), 5);
    foreach (ty_counts[v]) `check_range(ty_counts[v], 115, 205);
    // 80 of each expected of 400
    `checkd(kind_counts.num(), 5);
    foreach (kind_counts[v]) `check_range(kind_counts[v], 50, 110);
    // 17 of each of S2, S5 and S9 expected of 50
    `checkd(sc_counts.num(), 3);
    foreach (sc_counts[v]) `check_range(sc_counts[v], 6, 28);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
