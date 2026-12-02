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

// The constraints that a selector with a dist chooses leave very different numbers of solutions
class Cls;
  rand int sel;
  rand bit [15:0] arr[90];
  // One selector with a dist of its own; the constraints it picks limit every element,
  // with very different numbers of solutions: 10, 100 and 7000 values per element
  constraint c_sel {sel dist {1 := 1, 2 := 3, 3 := 4};}
  constraint c_arr {
    if (sel == 1) foreach (arr[i]) arr[i] inside {[20:29]};
    else if (sel == 2) foreach (arr[i]) arr[i] inside {[200:299]};
    else foreach (arr[i]) arr[i] inside {[3000:9999]};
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

  // What the selector's value allows an element
  function automatic bit allowed(int sel, bit [15:0] v);
    case (sel)
      1: return v >= 20 && v <= 29;
      2: return v >= 200 && v <= 299;
      3: return v >= 3000 && v <= 9999;
      default: return 0;
    endcase
  endfunction

  initial begin
    automatic SignedSel s = new;
    automatic RangeSel r = new;
    automatic TwoDists d = new;
    int scount[3];
    real chi;
    for (int n = 0; n < N; ++n) begin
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
    // Chi-square against the weights, 2 degrees of freedom: p = 0.001 at 13.82
    begin
      automatic Cls obj = new;
      automatic int count[4] = '{default: 0};
      // Quarters of the ranges of selector values 2 and 3
      automatic int quart[4][4] = '{default: 0};
      real e;
      real q;
      real w[4];
      for (int n = 0; n < 240; ++n) begin
        if (obj.randomize() != 1) `stop;
        if (!(obj.sel inside {1, 2, 3})) `stop;
        count[obj.sel]++;
        foreach (obj.arr[i]) begin
          if (!allowed(obj.sel, obj.arr[i])) `stop;
          if (obj.sel == 2) quart[2][(obj.arr[i] - 200) / 25]++;
          if (obj.sel == 3) quart[3][(obj.arr[i] - 3000) / 1750]++;
        end
      end
      // Selector as often as weights 1 : 3 : 4
      // Chi-square, 2 degrees of freedom; a correct draw exceeds 27.6 with probability 1e-6
      w = '{0, 1.0 / 8, 3.0 / 8, 4.0 / 8};
      chi = 0;
      for (int s = 1; s <= 3; ++s) begin
        e = 240 * w[s];
        chi += (count[s] - e) * (count[s] - e) / e;
      end
      if (chi > 27.6) begin
        $write("%%Error: selector chi=%f counts=%p\n", chi, count);
        `stop;
      end
      // Elements spread over the range their selector value allows
      // Chi-square, 3 degrees of freedom; a correct draw exceeds 30.7 with probability 1e-6
      for (int s = 2; s <= 3; ++s) begin
        q = quart[s].sum() / 4.0;
        chi = 0;
        for (int k = 0; k < 4; ++k) chi += (quart[s][k] - q) * (quart[s][k] - q) / q;
        if (chi > 30.7) begin
          $write("%%Error: sel=%0d quarters %p chi=%f\n", s, quart[s], chi);
          `stop;
        end
      end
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
