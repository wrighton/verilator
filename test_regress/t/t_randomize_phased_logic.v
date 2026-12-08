// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The logic of solves phase by phase (solve...before): QF_ABV, unprobed for a solve of few
// constraints or of an operation bit-blasting solves slowly, as these. A solve of many
// constraints takes QF_BV if z3's SMT core finds its first check hard: see
// t_randomize_uniform_phased.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Small;
  rand bit [2:0] small_a, small_b;
  constraint c {
    small_a + small_b < 6;
    solve small_a before small_b;
  }
endclass

class SmallSoft;
  rand bit [2:0] soft_a, soft_b;
  constraint c {
    soft_a + soft_b < 6;
    soft soft_a == 2;
    soft soft_b == 3;
    soft_a != 2;
    solve soft_a before soft_b;
  }
endclass

class Ordered;
  rand bit [3:0] ord_x, ord_y, ord_z;
  constraint c {
    ord_x < ord_y;
    ord_y < ord_z;
    solve ord_x before ord_y;
    solve ord_y before ord_z;
  }
endclass

class Summed;
  rand bit [15:0] sum_p, sum_q;
  rand bit [15:0] sum_r[24];
  constraint c {
    sum_p < 100;
    sum_q > sum_p;
    foreach (sum_r[i]) sum_r[i] < sum_q;
    sum_r.sum() with (32'(item)) < 32'd100000;
    solve sum_p before sum_q;
  }
endclass

// A shift by a variable amount, which bit-blasting solves many times slower, keeps QF_ABV
class Shifted;
  rand bit [63:0] shift_a, shift_b, shift_c;
  constraint c {
    shift_a != 0;
    shift_c == shift_a >> shift_b;
    solve shift_b before shift_a;
  }
endclass

module t;
  initial begin
    int ok;
    repeat (8) begin
      // A new object each time
      automatic Small sm = new;
      automatic SmallSoft soft_obj = new;
      automatic Ordered ord = new;
      automatic Summed summed = new;
      automatic Shifted shifted = new;
      ok = sm.randomize();
      `checkd(ok, 1);
      if (sm.small_a + sm.small_b >= 6) `stop;
      ok = soft_obj.randomize();
      `checkd(ok, 1);
      `checkd(soft_obj.soft_b, 3);
      if (soft_obj.soft_a == 2 || soft_obj.soft_a + soft_obj.soft_b >= 6) `stop;
      ok = ord.randomize();
      `checkd(ok, 1);
      if (!(ord.ord_x < ord.ord_y && ord.ord_y < ord.ord_z)) `stop;
      ok = summed.randomize();
      `checkd(ok, 1);
      if (summed.sum_p >= 100 || summed.sum_q <= summed.sum_p) `stop;
      foreach (summed.sum_r[i]) if (summed.sum_r[i] >= summed.sum_q) `stop;
      ok = shifted.randomize();
      `checkd(ok, 1);
      `checkd(shifted.shift_c, shifted.shift_a >> shifted.shift_b);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
