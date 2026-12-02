// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

typedef enum int {
  S_A,
  S_B,
  S_C,
  S_D,
  S_E
} sel_e;

// A selector drawn by its own dist chooses the range of each element: each branch is taken as
// often as the dist's weights give (IEEE 1800-2023 18.5.3)
class Weighted;
  rand sel_e sel;
  rand int arr[80];
  constraint c_sel {sel dist {S_A := 5, S_B := 10, S_C := 20, S_D := 15, S_E := 50};}
  constraint c_arr {
    if (sel == S_A) foreach (arr[i]) arr[i] == 0;
    else if (sel == S_B) foreach (arr[i]) arr[i] inside {[0 : 5]};
    else if (sel == S_C) foreach (arr[i]) arr[i] inside {[100 : 300]};
    else if (sel == S_D) foreach (arr[i]) arr[i] inside {[5 : 15]};
    else foreach (arr[i]) arr[i] inside {[0 : 100]};
  }
endclass

// A signed selector, with values of the dist no branch takes
class SignedSel;
  rand byte s;
  rand int arr[80];
  constraint c_sel {s dist {-3 := 1, 5 := 1, 9 := 2};}
  constraint c_arr {
    if (s < 0) foreach (arr[i]) arr[i] inside {[-20 : -10]};
    else if (s == 5) foreach (arr[i]) arr[i] inside {[40 : 50]};
  }
endclass

// A selector whose dist has a range item
class RangeSel;
  rand bit [3:0] s;
  rand int arr[80];
  constraint c_sel {s dist {[0 : 1] :/ 1, 2 := 3};}
  constraint c_arr {
    if (s <= 1) foreach (arr[i]) arr[i] inside {[0 : 9]};
    else foreach (arr[i]) arr[i] inside {[20 : 29]};
  }
endclass

// Another variable with two dists beside a selector drawn by its own
class TwoDists;
  rand bit [1:0] sel;
  rand bit [1:0] x;
  rand int arr[80];
  constraint c_sel {sel dist {0 := 1, 1 := 1};}
  constraint c_x1 {x dist {0 := 1, 1 := 1};}
  constraint c_x2 {x dist {1 := 1, 2 := 1};}
  constraint c_arr {
    if (sel == 0) foreach (arr[i]) arr[i] inside {[0 : 9]};
    else foreach (arr[i]) arr[i] inside {[20 : 29]};
  }
endclass

module t;
  localparam int N = 300;
  int lo[5] = '{0, 0, 100, 5, 0};
  int hi[5] = '{0, 5, 300, 15, 100};
  int weight[5] = '{5, 10, 20, 15, 50};
  initial begin
    automatic Weighted w = new;
    automatic SignedSel s = new;
    automatic RangeSel r = new;
    automatic TwoDists d = new;
    int count[5];
    int scount[3];
    real chi;
    for (int n = 0; n < N; ++n) begin
      if (w.randomize() != 1) `stop;
      ++count[w.sel];
      foreach (w.arr[i]) `check_range(w.arr[i], lo[w.sel], hi[w.sel]);
      if (s.randomize() != 1) `stop;
      if (s.s == -3) begin
        ++scount[0];
        foreach (s.arr[i]) `check_range(s.arr[i], -20, -10);
      end else if (s.s == 5) begin
        ++scount[1];
        foreach (s.arr[i]) `check_range(s.arr[i], 40, 50);
      end else begin
        `check_range(s.s, 9, 9);
        ++scount[2];
      end
    end
    for (int n = 0; n < 10; ++n) begin
      if (r.randomize() != 1) `stop;
      `checkd(r.s <= 2, 1'b1);
      foreach (r.arr[i]) `check_range(r.arr[i], r.s <= 1 ? 0 : 20, r.s <= 1 ? 9 : 29);
      if (d.randomize() != 1) `stop;
      `checkd(d.sel <= 1, 1'b1);
      `checkd(d.x, 2'd1);
      foreach (d.arr[i]) `check_range(d.arr[i], d.sel == 0 ? 0 : 20, d.sel == 0 ? 9 : 29);
    end
    // Chi-square against the weights, 4 and 2 degrees of freedom: p = 0.001 at 18.47 and 13.82
    chi = 0;
    foreach (count[k]) begin
      automatic real e = real'(N) * weight[k] / 100.0;
      chi += (count[k] - e) * (count[k] - e) / e;
    end
    if (chi > 18.47) begin
      $write("%%Error: branch counts %p, chi-square %0.2f\n", count, chi);
      `stop;
    end
    chi = 0;
    foreach (scount[k]) begin
      automatic real e = real'(N) * (k == 2 ? 0.5 : 0.25);
      chi += (scount[k] - e) * (scount[k] - e) / e;
    end
    if (chi > 13.82) begin
      $write("%%Error: signed branch counts %p, chi-square %0.2f\n", scount, chi);
      `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
