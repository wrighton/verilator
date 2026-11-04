// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Elements of large arrays come out spread over their domains, with a bounded number of
// solver checks (the .py counts them)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  rand bit [7:0] f[120];
  rand bit [15:0] d[];
  rand bit [11:0] m[11][10];
  constraint c {
    foreach (f[i]) f[i] < 200;
    foreach (d[i]) d[i] >= 1000 && d[i] < 41000;
    foreach (m[i, j]) m[i][j] > 100 && m[i][j] <= 3000;
  }
  function new;
    d = new[110];
  endfunction
endclass

// Each wide element splits into parts that can each change, so spreading it takes a
// satisfied check per element, past the limit on those
`define WIDE(n) \
  rand bit [255:0] w``n[3]; \
  constraint c_w``n { \
    foreach (w``n[i]) { \
      w``n[i][7:0] == 8'(i); \
      w``n[i][135:128] == 8'(i); \
    } \
  }
class Wide;
  `WIDE(0) `WIDE(1) `WIDE(2) `WIDE(3) `WIDE(4) `WIDE(5) `WIDE(6) `WIDE(7) `WIDE(8) `WIDE(9)
  `WIDE(10) `WIDE(11) `WIDE(12) `WIDE(13) `WIDE(14) `WIDE(15) `WIDE(16) `WIDE(17) `WIDE(18)
  `WIDE(19) `WIDE(20) `WIDE(21) `WIDE(22) `WIDE(23)
endclass

module t;
  // Whether a count of n draws with odds 1/2 is within 5.5 sigma, false alarm 4e-8
  function automatic bit fair(int count, int n);
    real dev = count - n / 2.0;
    return dev * dev <= 5.5 * 5.5 * n / 4.0;
  endfunction

  initial begin
    automatic Wide wide = new;
    automatic int randomize_result;
    begin
      automatic Cls c = new;
      automatic int ok;
      automatic int low[3] = '{default: 0};
      automatic int odd[3] = '{default: 0};
      automatic int n[3] = '{default: 0};
      for (int r = 0; r < 4; r++) begin
        ok = c.randomize();
        `checkd(ok, 1);
        `checkd(c.d.size(), 110);
        foreach (c.f[i]) begin
          `checkd(c.f[i] < 200, 1);
          low[0] += int'(c.f[i] < 100);
          odd[0] += int'(c.f[i][0]);
          n[0]++;
        end
        foreach (c.d[i]) begin
          `checkd(c.d[i] >= 1000 && c.d[i] < 41000, 1);
          low[1] += int'(c.d[i] < 21000);
          odd[1] += int'(c.d[i][0]);
          n[1]++;
        end
        foreach (c.m[i, j]) begin
          `checkd(c.m[i][j] > 100 && c.m[i][j] <= 3000, 1);
          low[2] += int'(c.m[i][j] <= 1550);
          odd[2] += int'(c.m[i][j][0]);
          n[2]++;
        end
      end
      // Each element falls in either half of its range, and is odd, with odds 1/2
      for (int k = 0; k < 3; k++) begin
        `checkd(fair(low[k], n[k]), 1);
        `checkd(fair(odd[k], n[k]), 1);
      end
    end
    randomize_result = wide.randomize();
    `checkd(randomize_result, 1);
    foreach (wide.w0[i]) begin
      `checkd(wide.w0[i][7:0], 8'(i));
      `checkd(wide.w23[i][135:128], 8'(i));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
