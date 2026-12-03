// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Classes each with a 116-bit variable beside the one checked, so their spaces are too large
// to enumerate a cell of, which a uniform draw of the solutions (IEEE 1800-2023 18.5.9) is
// approached in. Each row is a chi-square against the expected counts: of each bit set, a
// degree of freedom per bit, or of each position of a one-hot value.

// Variables whose bits are constrained together: no farther from a uniform draw than the
// samples drawn
class Pop;
  rand bit [15:0] v;
  rand bit [115:0] w;
  constraint c_w {w[3:0] != 4'd0;}
  constraint c_v {$countones(v) == 3;}
endclass
class OneHot;
  rand bit [15:0] v;
  rand bit [115:0] w;
  constraint c_w {w[3:0] != 4'd0;}
  constraint c_v {$countones(v) == 1;}
endclass

// A variable bounded below, beside the members of objects of a handle array that a constraint
// reads with another variable: those keep the sample's values, so the variable gets the moves
class Item;
  rand bit [7:0] v;
endclass
class Holder;
  rand bit [31:0] a;
  rand Item items[24];
  rand bit [7:0] y;
  constraint c_a {a >= 32'h80;}
  constraint c_items {foreach (items[i]) items[i].v != y;}
  function new();
    foreach (items[i]) items[i] = new;
  endfunction
endclass

module t;
  localparam int CALLS = 200;
  localparam int CALLS_BITS = 1000;  // Of Pop and OneHot, whose samples are farther apart

  function automatic real bitsChi(int counts[], int calls, real p);
    real chi = 0;
    foreach (counts[i]) begin
      automatic real d = counts[i] - calls * p;
      chi += d * d / (calls * p * (1 - p));
    end
    return chi;
  endfunction

  task automatic checkChi(string name, real chi, real bound);
    if (chi > bound) begin
      $write("%%Error: %s, chi-square %0.1f over %0.1f\n", name, chi, bound);
      `stop;
    end
  endtask

  initial begin
    automatic Pop p = new;
    automatic OneHot o = new;
    automatic Holder h = new;
    automatic int ok;
    automatic int popCounts[] = new[16];
    automatic int oneHotCounts[16];
    automatic int holderCounts[] = new[32];
    automatic real chi = 0;
    // Variables of a call without a class: given, in a small range, or nearly free
    automatic bit [47:0] a_wide;
    automatic bit [39:0] b_arr[3];
    automatic bit [6:0] c_small;
    automatic bit [87:0] free_bits;
    automatic bit [87:0] previous = '0;
    automatic int freeCounts[] = new[88];
    automatic int smallCounts[int];
    repeat (CALLS) begin
      ok = std::randomize(c_small, b_arr, a_wide) with {
        b_arr[2] < 40'hff_ffff_f000;
        b_arr[1] == 40'h12_3456_789a;
        c_small >= 7'd100;
        c_small < 7'd104;
        a_wide > 48'd77;
      };
      `checkd(ok, 1);
      `checkd(b_arr[1], 40'h12_3456_789a);
      `checkd(c_small inside {[7'd100 : 7'd103]}, 1'b1);
      `checkd(a_wide > 48'd77 && b_arr[2] < 40'hff_ffff_f000, 1'b1);
      smallCounts[int'(c_small)]++;
      free_bits = {b_arr[2], a_wide};
      // No two calls have the same value of either, but once in 10**9 runs
      `checkd(free_bits[87:48] == previous[87:48], 1'b0);
      `checkd(free_bits[47:0] == previous[47:0], 1'b0);
      previous = free_bits;
      foreach (freeCounts[i]) freeCounts[i] += int'(free_bits[i]);
    end
    `checkd(smallCounts.size(), 4);
    // p = 1e-6 at 166.3 for 88 degrees of freedom
    checkChi("free bits without a class", bitsChi(freeCounts, CALLS, 0.5), 166.3);
    repeat (CALLS) begin
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.a >= 32'h80, 1'b1);
      foreach (holderCounts[i]) holderCounts[i] += h.a[i];
    end
    repeat (CALLS_BITS) begin
      ok = p.randomize();
      `checkd(ok, 1);
      `checkd($countones(p.v), 3);
      foreach (popCounts[i]) popCounts[i] += p.v[i];
      ok = o.randomize();
      `checkd(ok, 1);
      `checkd($countones(o.v), 1);
      oneHotCounts[$clog2(o.v)]++;
    end
    // p = 1e-5 at 166.9 for 96 degrees of freedom, and 78.1 for 32
    checkChi("bounded beside handle array", bitsChi(holderCounts, CALLS, 0.5), 78.1);
    // The samples UniGen2 draws are far from uniform on these, so their bounds are above them
    // and far below what a respread from random values gave: they catch only a regression of
    // that size, not a smaller one
    checkChi("bits counted", bitsChi(popCounts, CALLS_BITS, 3.0 / 16), 1000);
    foreach (oneHotCounts[i]) begin
      automatic real d = oneHotCounts[i] - CALLS_BITS / 16.0;
      chi += d * d / (CALLS_BITS / 16.0);
    end
    checkChi("one-hot positions", chi, 350);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
