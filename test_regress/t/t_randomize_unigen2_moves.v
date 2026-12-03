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
    automatic int unsigned a[8];
    automatic Pop p = new;
    automatic OneHot o = new;
    automatic Holder h = new;
    automatic int ok;
    automatic int boundedCounts[] = new[96];
    automatic int popCounts[] = new[16];
    automatic int oneHotCounts[16];
    automatic int holderCounts[] = new[32];
    automatic real chi = 0;
    repeat (CALLS) begin
      // An array whose elements are only bounded below, as of a nic_core sequence: their
      // bits vary
      ok = std::randomize(a) with {
        a[0] == 32'h80;
        a[1] == 32'hffffffff;
        foreach (a[i]) a[i] >= 32'h80;
        a[2] inside {[32'h80 : 32'h100]};
        a[3] inside {[32'h80 : 32'h100]};
        a[4] inside {[32'h80 : 32'h100]};
      };
      `checkd(ok, 1);
      `checkd(a[0], 32'h80);
      `checkd(a[1], 32'hffffffff);
      for (int k = 2; k < 5; ++k) `checkd(a[k] inside {[32'h80 : 32'h100]}, 1'b1);
      for (int k = 5; k < 8; ++k) begin
        `checkd(a[k] >= 32'h80, 1'b1);
        for (int i = 0; i < 32; ++i) boundedCounts[(k - 5) * 32 + i] += a[k][i];
      end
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
    checkChi("bounded elements", bitsChi(boundedCounts, CALLS, 0.5), 166.9);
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
