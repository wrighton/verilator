// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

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

module t;
  localparam int N = 50;
  initial begin
    automatic Rows1 o1 = new;
    automatic Rows2 o2 = new;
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
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
