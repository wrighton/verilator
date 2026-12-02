// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The selector of each row is drawn by its dist, whose weights depend on the row, and picks
// the range of the row's elements
class Cls;
  rand bit [11:0] arr[70][3];
  rand bit sel[70];
  constraint c {
    foreach (sel[i]) sel[i] dist {0 := 1 + 3 * (i % 2), 1 := 4};
    foreach (arr[i, j]) {
      if (sel[i] < 1) {
        arr[i][j] >= 50 && arr[i][j] <= 89;
      } else {
        arr[i][j] >= 500 && arr[i][j] <= 539;
      }
    }
  }
endclass

module t;
  localparam int N = 200;
  // Chi-square with 35 degrees of freedom, exceeded with odds of 5e-7
  localparam real LIMIT = 92.08;

  initial begin
    Cls c;
    int ones[70];
    int ok;
    real p1;
    real chisq[2];
    c = new;
    ones = '{default: 0};
    for (int n = 0; n < N; n++) begin
      ok = c.randomize();
      `checkd(ok, 1);
      foreach (c.arr[i, j]) begin
        if (c.sel[i]) `checkd(c.arr[i][j] >= 500 && c.arr[i][j] <= 539, 1)
        else `checkd(c.arr[i][j] >= 50 && c.arr[i][j] <= 89, 1)
      end
      foreach (c.sel[i]) ones[i] += int'(c.sel[i]);
    end
    // Even rows take the second range with odds 4/5, odd rows with odds 1/2
    chisq = '{0.0, 0.0};
    foreach (ones[i]) begin
      p1 = (i % 2 == 1) ? 0.5 : 0.8;
      chisq[i % 2] += (ones[i] - N * p1) ** 2 / (N * p1 * (1.0 - p1));
    end
    `checkd(chisq[0] < LIMIT, 1);
    `checkd(chisq[1] < LIMIT, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
