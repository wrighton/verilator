// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

typedef enum {
  IMMED,
  FAST,
  MED,
  SLOW
} speed_e;

// Row chains (see t_randomize_spread_row) whose targets are the rows of two-dimensional
// arrays: by one foreach of two indices
class Rows1;
  rand bit [1:0] sel[8];
  rand bit [15:0] dly[8][50];
  constraint c_dly {
    foreach (dly[t, ii]) {
      if (sel[t] == 0) dly[t][ii] inside {[0 : 9]};
      else if (sel[t] == 1) dly[t][ii] inside {[10 : 29]};
      else dly[t][ii] inside {[100 : 139]};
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
  rand speed_e speed[8];
  rand int dly[8][40];
  constraint c_speed {
    foreach (speed[cc]) speed[cc] dist {IMMED := 30, FAST := 40, MED := 25, SLOW := 5};
  }
  constraint c_dly {
    foreach (dly[t, ii]) {
      if (speed[t] == IMMED) {
        dly[t][ii] == 0;
      } else if (speed[t] == FAST) {
        dly[t][ii] dist {[0 : 3] := 80, [4 : 10] := 20};
      } else if (speed[t] == MED) {
        dly[t][ii] inside {[10 : 40]};
      } else if (speed[t] == SLOW) {
        dly[t][ii] dist {[40 : 2000] :/ 10, [10 : 20] :/ 90};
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
      foreach (o1.dly[t, ii]) begin
        case (o1.sel[t])
          0: if (o1.dly[t][ii] > 9) `stop;
          1: if (o1.dly[t][ii] < 10 || o1.dly[t][ii] > 29) `stop;
          default: if (o1.dly[t][ii] < 100 || o1.dly[t][ii] > 139) `stop;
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
      foreach (o3.speed[t]) begin
        ++cnt[o3.speed[t]];
        foreach (o3.dly[t][ii]) begin
          case (o3.speed[t])
            IMMED: if (o3.dly[t][ii] != 0) `stop;
            FAST: if (o3.dly[t][ii] < 0 || o3.dly[t][ii] > 10) `stop;
            MED: if (o3.dly[t][ii] < 10 || o3.dly[t][ii] > 40) `stop;
            default: if (o3.dly[t][ii] < 10 || o3.dly[t][ii] > 2000) `stop;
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
      $write("%%Error: speed counts %p, chi-square %0.2f\n", cnt, chi);
      `stop;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
