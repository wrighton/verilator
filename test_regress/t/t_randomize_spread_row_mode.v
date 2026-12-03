// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// Row chains (see t_randomize_spread_row) with constraint_mode() off: of the chain, the
// rows are free; of the selector's domain, it takes any value; of the selector's dist, its
// rows are chains whose selector no dist draws. Of more bits than UniGen2 samples.
class Rows;
  rand bit [1:0] sel[80];
  rand bit [15:0] arr[80];
  constraint c_dom {foreach (sel[i]) sel[i] inside {[0 : 2]};}
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] inside {[0 : 9]};
      else if (sel[i] == 1) arr[i] inside {[10 : 29]};
      else arr[i] inside {[100 : 139]};
    }
  }
endclass

class Drawn;
  rand bit [1:0] sel[80];
  rand int arr[80];
  constraint c_sel {foreach (sel[i]) sel[i] dist {0 := 1, 1 := 2, [2 : 3] :/ 3};}
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] == 7;
      else if (sel[i] == 1) arr[i] inside {[10 : 40]};
      else arr[i] inside {[100 : 200]};
    }
  }
endclass

module t;
  initial begin
    automatic Rows r = new;
    automatic Drawn d = new;
    bit seen3;
    bit seenFree;
    for (int n = 0; n < 60; ++n) begin
      r.c_row.constraint_mode(n % 3 != 1);
      r.c_dom.constraint_mode(n % 3 != 2);
      if (r.randomize() != 1) `stop;
      foreach (r.sel[i]) begin
        if (r.c_dom.constraint_mode() && r.sel[i] > 2) `stop;
        if (r.sel[i] == 3) seen3 = 1;
        if (!r.c_row.constraint_mode()) begin
          if (r.arr[i] > 139) seenFree = 1;
        end else if (r.sel[i] == 0) begin
          if (r.arr[i] > 9) `stop;
        end else if (r.sel[i] == 1) begin
          if (r.arr[i] < 10 || r.arr[i] > 29) `stop;
        end else if (r.arr[i] < 100 || r.arr[i] > 139) begin
          `stop;
        end
      end
      d.c_sel.constraint_mode(n % 2 != 0);
      if (d.randomize() != 1) `stop;
      foreach (d.sel[i]) begin
        case (d.sel[i])
          0: if (d.arr[i] != 7) `stop;
          1: if (d.arr[i] < 10 || d.arr[i] > 40) `stop;
          default: if (d.arr[i] < 100 || d.arr[i] > 200) `stop;
        endcase
      end
    end
    if (!seen3 || !seenFree) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
