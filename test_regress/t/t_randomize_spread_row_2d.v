// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

typedef enum {
  L0,
  L1,
  L2,
  L3
} level_e;

// Row chains (see t_randomize_spread_row) whose targets are the rows of two-dimensional
// arrays: by one foreach of two indices
class Rows1;
  rand bit [1:0] sel[8];
  rand bit [15:0] amount[8][50];
  constraint c_amount {
    foreach (amount[t, ii]) {
      if (sel[t] == 0) amount[t][ii] inside {[0 : 9]};
      else if (sel[t] == 1) amount[t][ii] inside {[10 : 29]};
      else amount[t][ii] inside {[100 : 139]};
    }
  }
endclass

// By two foreachs
class Rows2;
  rand bit [1:0] sel[8];
  rand bit [15:0] gap[8][20];
  constraint c_gap {
    foreach (gap[t]) {
      foreach (gap[t][k]) {
        if (sel[t] == 0 || sel[t] == 1) gap[t][k] inside {[0 : 7]};
        else gap[t][k] inside {[100 : 200]};
      }
    }
  }
endclass

// Of an enum selector drawn by its dist, declared element by element
class Rows3;
  rand level_e level[8];
  rand int amount[8][40];
  constraint c_level {
    foreach (level[cc]) level[cc] dist {L0 := 30, L1 := 40, L2 := 25, L3 := 5};
  }
  constraint c_amount {
    foreach (amount[t, ii]) {
      if (level[t] == L0) {
        amount[t][ii] == 0;
      } else if (level[t] == L1) {
        amount[t][ii] dist {[0 : 3] := 80, [4 : 10] := 20};
      } else if (level[t] == L2) {
        amount[t][ii] inside {[10 : 40]};
      } else if (level[t] == L3) {
        amount[t][ii] dist {[40 : 2000] :/ 10, [10 : 20] :/ 90};
      }
    }
  }
endclass

module t;
  localparam int N = 50;
  localparam int WEIGHT[4] = '{30, 40, 25, 5};
  initial begin
    automatic Rows1 o1 = new;
    automatic Rows2 o2 = new;
    automatic Rows3 o3 = new;
    int cnt[4];
    real chi;
    for (int n = 0; n < N; ++n) begin
      if (o1.randomize() != 1) `stop;
      foreach (o1.amount[t, ii]) begin
        case (o1.sel[t])
          0: if (o1.amount[t][ii] > 9) `stop;
          1: if (o1.amount[t][ii] < 10 || o1.amount[t][ii] > 29) `stop;
          default: if (o1.amount[t][ii] < 100 || o1.amount[t][ii] > 139) `stop;
        endcase
      end
      if (o2.randomize() != 1) `stop;
      foreach (o2.gap[t, k]) begin
        if (o2.sel[t] < 2) begin
          if (o2.gap[t][k] > 7) `stop;
        end else if (o2.gap[t][k] < 100 || o2.gap[t][k] > 200) begin
          `stop;
        end
      end
      if (o3.randomize() != 1) `stop;
      foreach (o3.level[t]) begin
        ++cnt[o3.level[t]];
        foreach (o3.amount[t][ii]) begin
          case (o3.level[t])
            L0: if (o3.amount[t][ii] != 0) `stop;
            L1: if (o3.amount[t][ii] < 0 || o3.amount[t][ii] > 10) `stop;
            L2: if (o3.amount[t][ii] < 10 || o3.amount[t][ii] > 40) `stop;
            default: if (o3.amount[t][ii] < 10 || o3.amount[t][ii] > 2000) `stop;
          endcase
        end
      end
    end
    // Chi-square of the speeds against the weights, 3 degrees of freedom: p = 1e-5 at 25.90
    chi = 0;
    foreach (cnt[k]) begin
      automatic real e = real'(N) * 8 * WEIGHT[k] / 100.0;
      chi += (cnt[k] - e) * (cnt[k] - e) / e;
    end
    if (chi > 25.90) begin
      $write("%%Error: level counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
