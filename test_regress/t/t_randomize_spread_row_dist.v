// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// The range of each element of an array chosen by the element of the same row of a selector
// array its dist draws, by weights that differ by row (IEEE 1800-2023 18.5.3): of even rows
// 1, 2 and 3, of odd rows 2, 2 and 2. Of more bits than UniGen2 samples, so spread.
class Rows;
  rand bit [1:0] sel[80];
  rand int arr[80];
  constraint c_sel {foreach (sel[i]) sel[i] dist {0 := 1 + i % 2, 1 := 2, 2 := 3 - i % 2};}
  constraint c_row {
    foreach (arr[i]) {
      if (sel[i] == 0) arr[i] == 7;
      else if (sel[i] == 1) arr[i] inside {[10 : 40]};
      else if (sel[i] == 2) arr[i] dist {[0 : 3] := 1, [100 : 200] :/ 1};
    }
  }
endclass

module t;
  localparam int N = 200;
  localparam int WEIGHT[2][3] = '{'{1, 2, 3}, '{2, 2, 2}};
  initial begin
    automatic Rows o = new;
    int cnt[2][3];
    real chi;
    for (int n = 0; n < N; ++n) begin
      if (o.randomize() != 1) `stop;
      foreach (o.sel[i]) begin
        case (o.sel[i])
          0: if (o.arr[i] != 7) `stop;
          1: if (o.arr[i] < 10 || o.arr[i] > 40) `stop;
          2: if (!(o.arr[i] inside {[0 : 3], [100 : 200]})) `stop;
          default: `stop;
        endcase
        ++cnt[i % 2][o.sel[i]];
      end
    end
    // Chi-square of each parity's branches against its weights, 2 degrees of freedom:
    // p = 0.001 at 13.82
    for (int p = 0; p < 2; ++p) begin
      chi = 0;
      for (int k = 0; k < 3; ++k) begin
        automatic real e = real'(N) * 40 * WEIGHT[p][k] / 6.0;
        chi += (cnt[p][k] - e) * (cnt[p][k] - e) / e;
      end
      if (chi > 13.82) begin
        $write("%%Error: parity %0d branch counts %0d %0d %0d, chi-square %0.2f\n", p,
               cnt[p][0], cnt[p][1], cnt[p][2], chi);
        `stop;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
