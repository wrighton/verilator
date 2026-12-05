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

// Rows near their most, short of it by 2, of 16, 20 and 40 elements
class NearFull;
  rand bit [4:0] m16[16][16];
  rand bit [4:0] m20[16][20];
  rand bit [4:0] m40[6][40];
  constraint c {
    foreach (m16[i, j]) m16[i][j] < 5'd16;
    foreach (m20[i, j]) m20[i][j] < 5'd16;
    foreach (m40[i, j]) m40[i][j] < 5'd16;
    foreach (m16[i]) m16[i].sum() with (int'(item)) == 16 * 15 - 2;
    foreach (m20[i]) m20[i].sum() with (int'(item)) == 20 * 15 - 2;
    foreach (m40[i]) m40[i].sum() with (int'(item)) == 40 * 15 - 2;
  }
endclass

module t;

  initial begin
    // Test: rows near their most are a uniform draw of the compositions of their sum: of n
    // elements, 2 short of their most in one element in n of n + n * (n - 1) / 2 ways
    automatic NearFull nf = new;
    automatic int randomize_result;
    automatic int singles[3];
    automatic int rows[3];
    automatic int sizes[3] = '{16, 20, 40};
    for (int call = 0; call < 8; ++call) begin
      randomize_result = nf.randomize();
      `checkd(randomize_result, 1);
      foreach (nf.m16[i]) begin
        automatic int sum = 0;
        automatic int full = 0;
        foreach (nf.m16[i][j]) begin
          if (nf.m16[i][j] > 5'd15) `stop;
          sum += int'(nf.m16[i][j]);
          if (nf.m16[i][j] == 5'd15) ++full;
        end
        `checkd(sum, 16 * 15 - 2);
        ++rows[0];
        if (full == 15) ++singles[0];
      end
      foreach (nf.m20[i]) begin
        automatic int sum = 0;
        automatic int full = 0;
        foreach (nf.m20[i][j]) begin
          if (nf.m20[i][j] > 5'd15) `stop;
          sum += int'(nf.m20[i][j]);
          if (nf.m20[i][j] == 5'd15) ++full;
        end
        `checkd(sum, 20 * 15 - 2);
        ++rows[1];
        if (full == 19) ++singles[1];
      end
      foreach (nf.m40[i]) begin
        automatic int sum = 0;
        automatic int full = 0;
        foreach (nf.m40[i][j]) begin
          if (nf.m40[i][j] > 5'd15) `stop;
          sum += int'(nf.m40[i][j]);
          if (nf.m40[i][j] == 5'd15) ++full;
        end
        `checkd(sum, 40 * 15 - 2);
        ++rows[2];
        if (full == 39) ++singles[2];
      end
    end
    foreach (sizes[k]) begin
      automatic real p = 2.0 / (sizes[k] + 1);
      automatic real expected = rows[k] * p;
      automatic real others = rows[k] - expected;
      automatic real chi2 = (singles[k] - expected) ** 2 / expected;
      chi2 += (rows[k] - singles[k] - others) ** 2 / others;
      // Of chi-squared of 1 degree of freedom, a value exceeded with a chance below 1e-6
      if (chi2 > 24.0) begin
        $write("%%Error: %s:%0d: n=%0d singles=%0d of %0d chi2=%f\n", `__FILE__, `__LINE__,
               sizes[k], singles[k], rows[k], chi2);
        `stop;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
