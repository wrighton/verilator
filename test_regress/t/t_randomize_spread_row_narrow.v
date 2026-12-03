// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// Row chains (see t_randomize_spread_row) of arrays narrow enough for UniGen2, of spaces
// too large for it to enumerate a cell of: each row takes a branch as often as its share of
// the solutions (IEEE 1800-2023 18.5.9). Of a row of one element, the branches hold 1, 4
// and 16 solutions; of a row of two elements, 1, 16 and 256.
class Rows #(int ROWS = 4);
  rand bit [1:0] sel[ROWS];
  rand bit [3:0] arr[ROWS];
  constraint c_dom {foreach (sel[i]) sel[i] inside {[0 : 2]};}
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] inside {[0 : 0]};
      else if (sel[i] == 1) arr[i] inside {[0 : 3]};
      else arr[i] inside {[0 : 15]};
    }
  }
endclass

class Rows2d;
  rand bit [1:0] sel[8];
  rand bit [3:0] arr[8][2];
  constraint c_dom {foreach (sel[i]) sel[i] inside {[0 : 2]};}
  constraint c_row {
    foreach (arr[i, j]) {
      if (sel[i] == 0) arr[i][j] inside {[0 : 0]};
      else if (sel[i] == 1) arr[i][j] inside {[0 : 3]};
      else arr[i][j] inside {[0 : 15]};
    }
  }
endclass

// A chain beside an independent part coupling two variables: only the part holding the chain
// is spread, the other sampled as without it (IEEE 1800-2023 18.5.9), x then below y as often
// as each pair: the mean of x is 84.67
class Mixed;
  rand bit [1:0] sel;
  rand bit [3:0] arr[1];
  rand bit [7:0] x;
  rand bit [7:0] y;
  constraint c_dom {sel inside {[0 : 2]};}
  constraint c_chain {
    if (sel == 0) foreach (arr[i]) arr[i] == 0;
    else if (sel == 1) foreach (arr[i]) arr[i] inside {[0 : 3]};
    else foreach (arr[i]) arr[i] inside {[0 : 15]};
  }
  constraint c_xy {x < y;}
endclass

// A chain whose selector is held, of few terms: each element takes the values of the branch
// taken alike
class Held;
  rand bit [1:0] sel;
  rand bit [6:0] arr[6];
  constraint c_chain {
    if (sel == 0) foreach (arr[i]) arr[i] < 10;
    else if (sel == 1) foreach (arr[i]) arr[i] inside {[20 : 39]};
    else foreach (arr[i]) arr[i] >= 100;
  }
endclass

module t;
  // Chi-square of the branch counts against the shares, 2 degrees of freedom: p = 1e-5 at
  // 23.03, as the rows of one call are not independent draws
  function automatic void check(string name, int marg[3], real share[3]);
    automatic real total = share[0] + share[1] + share[2];
    automatic int n = marg[0] + marg[1] + marg[2];
    automatic real chi = 0;
    for (int k = 0; k < 3; ++k) begin
      automatic real e = real'(n) * share[k] / total;
      chi += (marg[k] - e) * (marg[k] - e) / e;
    end
    if (chi > 23.03) begin
      $write("%%Error: %s branch counts %0d %0d %0d, chi-square %0.2f\n", name, marg[0], marg[1],
             marg[2], chi);
      `stop;
    end
  endfunction

  initial begin
    automatic Rows #(4) r4 = new;
    automatic Rows #(80) r80 = new;
    automatic Rows2d r2 = new;
    automatic Mixed mx = new;
    automatic Held hd = new;
    int margMx[3];
    longint sumX;
    int heldCounts[128];
    real chiHeld;
    int marg4[3];
    int marg80[3];
    int marg2[3];
    for (int n = 0; n < 300; ++n) begin
      if (r4.randomize() != 1) `stop;
      foreach (r4.sel[i]) begin
        if (r4.sel[i] > 2 || (r4.sel[i] == 0 && r4.arr[i] != 0)
            || (r4.sel[i] == 1 && r4.arr[i] > 3)) `stop;
        ++marg4[r4.sel[i]];
      end
    end
    for (int n = 0; n < 30; ++n) begin
      if (r80.randomize() != 1) `stop;
      foreach (r80.sel[i]) begin
        if (r80.sel[i] > 2 || (r80.sel[i] == 0 && r80.arr[i] != 0)
            || (r80.sel[i] == 1 && r80.arr[i] > 3)) `stop;
        ++marg80[r80.sel[i]];
      end
    end
    for (int n = 0; n < 300; ++n) begin
      if (r2.randomize() != 1) `stop;
      foreach (r2.arr[i, j]) begin
        if (r2.sel[i] > 2 || (r2.sel[i] == 0 && r2.arr[i][j] != 0)
            || (r2.sel[i] == 1 && r2.arr[i][j] > 3)) `stop;
      end
      foreach (r2.sel[i]) ++marg2[r2.sel[i]];
    end
    for (int n = 0; n < 300; ++n) begin
      if (mx.randomize() != 1) `stop;
      if (mx.sel > 2 || mx.x >= mx.y) `stop;
      ++margMx[mx.sel];
      sumX += 64'(mx.x);
    end
    // Of 300 draws, the mean of x is 84.67, its standard error about 3.5; spreading the part
    // of x and y too takes it over 120
    if (sumX / 300 < 60 || sumX / 300 > 110) begin
      $write("%%Error: mean of x %0d\n", sumX / 300);
      `stop;
    end
    hd.sel.rand_mode(0);
    for (int n = 0; n < 600; ++n) begin
      hd.sel = 2'(n % 3);
      if (hd.randomize() != 1) `stop;
      foreach (hd.arr[i]) begin
        if (hd.sel == 0 && hd.arr[i] >= 10 || hd.sel == 1 && !(hd.arr[i] inside {[20 : 39]})
            || hd.sel == 2 && hd.arr[i] < 100) `stop;
        ++heldCounts[hd.arr[i]];
      end
    end
    // Chi-square of the elements' values against uniform in each branch, 55 degrees of
    // freedom: p = 1e-5 at 111.61, as the elements of one call are not independent draws
    chiHeld = 0;
    for (int v = 0; v < 128; ++v) begin
      automatic real e = v < 10 ? 1200.0 / 10 : v inside {[20 : 39]} ? 1200.0 / 20
                       : v >= 100 ? 1200.0 / 28 : 0;
      if (e > 0) chiHeld += (heldCounts[v] - e) * (heldCounts[v] - e) / e;
    end
    if (chiHeld > 111.61) begin
      $write("%%Error: held selector's elements, chi-square %0.2f\n", chiHeld);
      `stop;
    end
    check("rows of 4", marg4, '{1, 4, 16});
    check("chain beside a part", margMx, '{1, 4, 16});
    check("rows of 80", marg80, '{1, 4, 16});
    check("2-D rows", marg2, '{1, 16, 256});
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
