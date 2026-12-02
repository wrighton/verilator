// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

typedef enum int {
  S_A,
  S_B,
  S_C,
  S_D
} sel_e;

// Branches of a chain on a selector its dist draws: one nesting a conditional on state, with
// bounds on state in a branch of it, one a dist of each element, a last 'else' holding only a
// conditional on state, and a second chain on the same selector narrowing the same elements
class Items;
  rand sel_e sel;
  rand int arr[80];
  int mode = 0;
  int lo = 50;  // Bounds spreading does not describe
  int hi = 59;
  constraint c_sel {sel dist {S_A := 1, S_B := 1, S_C := 1, S_D := 1};}
  constraint c_arr {
    if (sel == S_A) {
      if (mode == 0) foreach (arr[i]) arr[i] inside {[0 : 9]};
      else foreach (arr[i]) arr[i] inside {[lo : hi]};
    } else if (sel == S_B) {
      foreach (arr[i]) arr[i] dist {[100 : 199] :/ 90, [1000 : 1099] :/ 10};
    } else if (sel == S_C) {
      foreach (arr[i]) arr[i] inside {[0 : 30]};
    } else {
      if (mode == 0) foreach (arr[i]) arr[i] inside {[200 : 209]};
      else foreach (arr[i]) arr[i] inside {[300 : 309]};
    }
  }
  constraint c_two {
    if (sel == S_C) foreach (arr[i]) arr[i] inside {[20 : 40]};
  }
endclass

// The chain of a selector whose dist is turned off: its branches are taken by their shares of
// the solutions (IEEE 1800-2023 18.5.9) where every item is described, here nearly always the
// second, of 200 values of each element against 10 or 11
class Shares;
  rand sel_e sel;
  rand int arr[80];
  constraint c_sel {sel dist {S_A := 1, S_B := 1, S_C := 1, S_D := 1};}
  constraint c_arr {
    if (sel == S_A) foreach (arr[i]) arr[i] inside {[0 : 9]};
    else if (sel == S_B) foreach (arr[i]) arr[i] dist {[100 : 199] :/ 90, [1000 : 1099] :/ 10};
    else if (sel == S_C) foreach (arr[i]) arr[i] inside {[20 : 30]};
    else foreach (arr[i]) arr[i] inside {[200 : 209]};
  }
endclass

// Of a branch whose bounds, on state, spreading does not describe: no branch is taken
class Undescribed;
  rand sel_e sel;
  rand int arr[80];
  int lo = 5;
  int hi = 5;
  constraint c_sel {sel dist {S_A := 1, S_B := 1, S_C := 1, S_D := 1};}
  constraint c_arr {
    if (sel == S_A) foreach (arr[i]) arr[i] inside {[lo : hi]};
    else if (sel == S_B) foreach (arr[i]) arr[i] inside {[100 : 199]};
    else if (sel == S_C) foreach (arr[i]) arr[i] inside {[20 : 30]};
    else foreach (arr[i]) arr[i] inside {[200 : 209]};
  }
endclass

module t;
  localparam int N = 200;
  initial begin
    automatic Items o = new;
    int count[4];
    int high;
    int low;
    high = 0;
    low = 0;
    for (int n = 0; n < N; ++n) begin
      o.mode = n % 2;
      if (o.randomize() != 1) `stop;
      ++count[o.sel];
      foreach (o.arr[i]) begin
        case (o.sel)
          S_A: `check_range(o.arr[i], o.mode != 0 ? 50 : 0, o.mode != 0 ? 59 : 9)
          S_B: begin
            if (o.arr[i] >= 1000) begin
              `check_range(o.arr[i], 1000, 1099)
              ++high;
            end else begin
              `check_range(o.arr[i], 100, 199)
              ++low;
            end
          end
          S_C: `check_range(o.arr[i], 20, 30)
          default: `check_range(o.arr[i], o.mode != 0 ? 300 : 200, o.mode != 0 ? 309 : 209)
        endcase
      end
    end
    // With the selector's dist off, its chain ties no branch, and the constraints hold
    o.c_sel.constraint_mode(0);
    o.mode = 0;
    for (int n = 0; n < 20; ++n) begin
      if (o.randomize() != 1) `stop;
      foreach (o.arr[i]) begin
        case (o.sel)
          S_A: `check_range(o.arr[i], 0, 9)
          S_B: if (!(o.arr[i] inside {[100 : 199], [1000 : 1099]})) `stop;
          S_C: `check_range(o.arr[i], 20, 30)
          default: `check_range(o.arr[i], 200, 209)
        endcase
      end
    end
    foreach (count[k]) `check_range(count[k], N / 8, N / 2)
    begin
      automatic Shares sh = new;
      automatic Undescribed un = new;
      int shCount[4];
      int unCount[4];
      sh.c_sel.constraint_mode(0);
      un.c_sel.constraint_mode(0);
      for (int n = 0; n < 50; ++n) begin
        if (sh.randomize() != 1) `stop;
        ++shCount[sh.sel];
        if (un.randomize() != 1) `stop;
        ++unCount[un.sel];
        if (un.sel == S_A) foreach (un.arr[i]) `check_range(un.arr[i], 5, 5)
      end
      // Nearly every solution is of the second branch; of the undescribed chain, a tie to the
      // first branch by shares that do not count its bounds would nearly always take it
      `check_range(shCount[S_B], 48, 50)
      `check_range(unCount[S_A], 0, 10)
    end
    // The elements' dist keeps its weights: 10% of them in the high range
    `check_range(high * 100 / (high + low), 5, 15)
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
