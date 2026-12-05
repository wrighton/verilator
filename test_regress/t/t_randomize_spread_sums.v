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

typedef bit [6:0] elem_t;

// Rows of a fixed-size array, each summing to a constant; tests of the distribution of values
class FixRows #(
    int ROWS = 40
);
  rand elem_t d[1:ROWS][5:2];
  constraint c {
    foreach (d[i, j]) d[i][j] < 7'd25;
    foreach (d[i]) d[i].sum() == 7'd48;
  }
endclass

// Rows of a queue of dynamic arrays of various sizes, by nested foreachs
class QueueRows;
  rand bit [6:0] q[$][];
  constraint c {
    q.size() == 30;
    foreach (q[i]) q[i].size() == 3 + i % 4;
    foreach (q[i]) foreach (q[i][j]) q[i][j] < 7'd20;
    foreach (q[i]) q[i].sum() == 7'(20 + i % 7);
  }
endclass

// Rows summing to the elements of another rand array, of fixed sizes, the foreach over the
// totals longer or shorter than the rows
class Totals;
  int ntotals;
  int sizes[];
  rand int unsigned n[];
  rand int unsigned x[][];
  constraint c {
    n.size() == ntotals;
    x.size() == sizes.size();
    foreach (x[f]) x[f].size() == sizes[f];
    foreach (x[f, l]) x[f][l] inside {[1 : 20]};
    foreach (n[f]) n[f] < 300;
    foreach (n[f]) x[f].sum() == n[f];
  }
endclass

// Rows whose elements are also constrained among themselves, and rows summed by a "with"
// that changes their values
class Ordered;
  rand bit [6:0] e[32][5];
  rand bit [3:0] g[8][3];
  constraint c {
    foreach (e[i, j]) e[i][j] inside {[2 : 20]};
    foreach (e[i]) {
      e[i].sum() == 7'd40;
      e[i][0] < e[i][1];
    }
    // Not spread as a sum: its 'with' changes the values, not only widens them
    foreach (g[i]) g[i].sum() with (int'($signed(item))) == -3;
  }
endclass

// Rows summing to the same rand variable, and rows of elements whose ranges have a hole
class Shared;
  rand bit [6:0] r[12][4];
  rand bit [6:0] t;
  rand bit [3:0] h[24][3];
  rand bit [5:0] z[20][4];
  constraint c {
    foreach (r[i, j]) r[i][j] < 7'd10;
    foreach (r[i]) r[i].sum() == t;
    foreach (h[i, j]) h[i][j] inside {[1 : 2], [7 : 8]};
    foreach (h[i]) h[i].sum() == 4'd12;
    foreach (z[i, j]) z[i][j] inside {0, 9};
    foreach (z[i]) z[i].sum() == 6'd18;
  }
endclass

// Rows of elements of a few values summing to nearly the most they can
class Tight;
  rand bit [7:0] t[20][8];
  constraint c {
    foreach (t[i, j]) t[i][j] <= 8'd3;
    foreach (t[i]) t[i].sum() == 8'd22;
  }
endclass

// Rows of wide elements, of sums too many ways make up to count them all
class Wide;
  int sums[16];
  rand bit [19:0] w[16][3];
  rand bit [19:0] h[4][3];
  constraint c {
    foreach (w[i, j]) w[i][j] <= 20'd1000000;
    foreach (w[i]) w[i].sum() with (32'(item)) == sums[i];
    foreach (h[i, j]) h[i][j] inside {[0 : 10], [999990 : 1000000]};
    foreach (h[i]) h[i].sum() with (32'(item)) == 1000005;
  }
endclass

// Rows summing to rand totals, of elements constrained at another index, and wrapping sums
class Totaled;
  rand bit [3:0] e[30][3];
  rand int unsigned n[30];
  rand bit [7:0] o[4][3];
  rand bit [3:0] wr[24][3];
  constraint c {
    foreach (e[i, j]) e[i][j] < 4'd10;
    foreach (n[k]) e[k].sum() with (32'(item)) == n[k];
    foreach (o[i, j]) o[i][j-1] < 8'd5;
    foreach (o[i]) o[i].sum() == 8'd13;
    foreach (wr[i]) wr[i].sum() == 4'd5;
  }
endclass

// Sums of whole arrays: of a fixed-size one, wrapping, of a dynamic one, widened, and of signed
// elements
class Whole;
  rand bit [4:0] w[48];
  rand bit [9:0] wd[];
  rand byte s[48];
  constraint c {
    w.sum() == 5'd9;
    wd.size() == 40;
    foreach (wd[i]) wd[i] inside {[3 : 70]};
    wd.sum() with (32'(item)) == 1300;
    foreach (s[i]) s[i] inside {[-20 : 20]};
    s.sum() == -8'sd35;
  }
endclass

// A sum of some elements of an array, and one of elements of two arrays, not sums of an array
class Partial;
  rand bit [7:0] p[3];
  rand bit [7:0] q[2];
  rand bit [7:0] r[2];
  constraint c {
    foreach (p[i]) p[i] < 8'd10;
    p[0] + p[1] == 8'd10;
    foreach (q[i]) q[i] < 8'd10;
    foreach (r[i]) r[i] < 8'd10;
    q[0] + r[1] == 8'd10;
  }
endclass

module t;
  // Number of the compositions of total into parts parts, each at most most
  function automatic real compositions(int total, int parts, int most);
    real counts[0:127];
    real next[0:127];
    foreach (counts[s]) counts[s] = s == 0 ? 1.0 : 0.0;
    for (int p = 0; p < parts; ++p) begin
      foreach (next[s]) begin
        next[s] = 0.0;
        for (int v = 0; v <= most && v <= s; ++v) next[s] += counts[s-v];
      end
      counts = next;
    end
    return counts[total];
  endfunction

  initial begin
    // Test: the values of the rows of a fixed-size array are a uniform draw of the
    // compositions of their sum, within the elements' range, each call
    automatic FixRows #(40) fix = new;
    automatic int randomize_result;
    automatic int counts[0:127];
    automatic int lows[7] = '{0, 1, 3, 6, 9, 13, 18};  // Lowest value of each bin
    automatic real chi2 = 0.0;
    #1;
    for (int call = 0; call < 8; ++call) begin
      randomize_result = fix.randomize();
      `checkd(randomize_result, 1);
      foreach (fix.d[i]) begin
        automatic int sum = 0;
        foreach (fix.d[i][j]) begin
          if (fix.d[i][j] > 7'd24) `stop;
          sum += int'(fix.d[i][j]);
          ++counts[fix.d[i][j]];
        end
        `checkd(sum, 48);
      end
    end
    for (int b = 0; b < 7; ++b) begin
      automatic int hi = b < 6 ? lows[b+1] - 1 : 24;
      automatic real expected = 0.0;
      automatic int seen = 0;
      for (int v = lows[b]; v <= hi; ++v) begin
        expected += 8 * 40 * 4 * compositions(48 - v, 3, 24) / compositions(48, 4, 24);
        seen += counts[v];
      end
      chi2 += (seen - expected) ** 2 / expected;
    end
    // Of chi-squared of 6 degrees of freedom, a value exceeded with a chance below 1e-6
    if (chi2 > 40.0) begin
      $write("%%Error: %s:%0d: chi2=%f\n", `__FILE__, `__LINE__, chi2);
      `stop;
    end
  end

  initial begin
    // Test: rows of a queue of dynamic arrays
    automatic QueueRows rows = new;
    automatic int randomize_result;
    #2;
    randomize_result = rows.randomize();
    `checkd(randomize_result, 1);
    `checkd(rows.q.size(), 30);
    foreach (rows.q[i]) begin
      automatic int sum = 0;
      `checkd(rows.q[i].size(), 3 + i % 4);
      foreach (rows.q[i][j]) begin
        if (rows.q[i][j] > 7'd19) `stop;
        sum += int'(rows.q[i][j]);
      end
      `checkd(sum, 20 + i % 7);
    end
  end

  initial begin
    // Test: rows summing to rand totals, the foreach over them longer or shorter than the rows
    automatic Totals tot = new;
    automatic int randomize_result;
    #3;
    tot.sizes = new[24];
    foreach (tot.sizes[f]) tot.sizes[f] = 1 + f % 9;
    for (int call = 0; call < 2; ++call) begin
      tot.ntotals = call != 0 ? 30 : 20;
      randomize_result = tot.randomize();
      `checkd(randomize_result, 1);
      foreach (tot.n[f]) begin
        automatic int sum = 0;
        if (f < 24) begin
          foreach (tot.x[f][l]) begin
            `check_range(tot.x[f][l], 1, 20);
            sum += int'(tot.x[f][l]);
          end
        end
        `checkd(tot.n[f], sum);
      end
      // Rows no total covers keep their elements' ranges
      for (int f = tot.ntotals; f < 24; ++f) begin
        foreach (tot.x[f][l]) `check_range(tot.x[f][l], 1, 20);
      end
    end
  end

  initial begin
    // Test: rows whose elements are ordered too
    automatic Ordered ord = new;
    automatic int randomize_result;
    #4;
    randomize_result = ord.randomize();
    `checkd(randomize_result, 1);
    foreach (ord.e[i]) begin
      automatic int sum = 0;
      foreach (ord.e[i][j]) begin
        `check_range(ord.e[i][j], 2, 20);
        sum += int'(ord.e[i][j]);
      end
      `checkd(sum, 40);
      if (ord.e[i][0] >= ord.e[i][1]) `stop;
    end
    foreach (ord.g[i]) begin
      automatic int sum = 0;
      foreach (ord.g[i][j]) sum += int'($signed(ord.g[i][j]));
      `checkd(sum, -3);
    end
  end

  initial begin
    // Test: rows summing to one rand variable, and with holes in their elements' range
    automatic Shared shared = new;
    automatic int randomize_result;
    #5;
    randomize_result = shared.randomize();
    `checkd(randomize_result, 1);
    foreach (shared.r[i]) begin
      automatic int sum = 0;
      foreach (shared.r[i][j]) begin
        if (shared.r[i][j] > 7'd9) `stop;
        sum += int'(shared.r[i][j]);
      end
      `checkd(sum, int'(shared.t));
    end
    foreach (shared.h[i]) begin
      automatic int sum = 0;
      foreach (shared.h[i][j]) begin
        if (!(shared.h[i][j] inside {[1 : 2], [7 : 8]})) `stop;
        sum += int'(shared.h[i][j]);
      end
      `checkd(sum, 12);
    end
    foreach (shared.z[i]) begin
      automatic int sum = 0;
      foreach (shared.z[i][j]) begin
        if (!(shared.z[i][j] inside {0, 9})) `stop;
        sum += int'(shared.z[i][j]);
      end
      `checkd(sum, 18);
    end
  end

  initial begin
    // Test: whole arrays
    automatic Whole whole = new;
    automatic int randomize_result;
    automatic int sum;
    #6;
    randomize_result = whole.randomize();
    `checkd(randomize_result, 1);
    sum = 0;
    foreach (whole.w[i]) sum += int'(whole.w[i]);
    `checkd(sum % 32, 9);
    `checkd(whole.wd.size(), 40);
    sum = 0;
    foreach (whole.wd[i]) begin
      `check_range(whole.wd[i], 3, 70);
      sum += int'(whole.wd[i]);
    end
    `checkd(sum, 1300);
    sum = 0;
    foreach (whole.s[i]) begin
      `check_range(whole.s[i], -20, 20);
      sum += int'(whole.s[i]);
    end
    `checkd((sum + 1024) % 256, 256 - 35);
  end

  initial begin
    // Test: of rows of few compositions, each is as likely: one of the 8 elements 1, or two 2
    automatic Tight tight = new;
    automatic int randomize_result;
    automatic int counts[4];
    automatic real expected[4] = '{0.0, 1.0 / 36, 7.0 / 36, 28.0 / 36};
    automatic real chi2 = 0.0;
    #8;
    for (int call = 0; call < 8; ++call) begin
      randomize_result = tight.randomize();
      `checkd(randomize_result, 1);
      foreach (tight.t[i]) begin
        automatic int sum = 0;
        foreach (tight.t[i][j]) begin
          if (tight.t[i][j] > 8'd3) `stop;
          sum += int'(tight.t[i][j]);
          ++counts[2'(tight.t[i][j])];
        end
        `checkd(sum, 22);
      end
    end
    `checkd(counts[0], 0);
    for (int v = 1; v < 4; ++v) begin
      chi2 += (counts[v] - 8 * 20 * 8 * expected[v]) ** 2 / (8 * 20 * 8 * expected[v]);
    end
    // Of chi-squared of 2 degrees of freedom, a value exceeded with a chance below 1e-6
    if (chi2 > 30.0) begin
      $write("%%Error: %s:%0d: chi2=%f\n", `__FILE__, `__LINE__, chi2);
      `stop;
    end
  end

  initial begin
    // Test: rows of wide elements, of sums near the middle, near the most, and with holes
    automatic Wide wide = new;
    automatic int randomize_result;
    #9;
    foreach (wide.sums[i]) wide.sums[i] = i % 3 == 0 ? 1500000 : i % 3 == 1 ? 2500000 : 2999995;
    randomize_result = wide.randomize();
    `checkd(randomize_result, 1);
    foreach (wide.w[i]) begin
      automatic int sum = 0;
      foreach (wide.w[i][j]) begin
        if (wide.w[i][j] > 20'd1000000) `stop;
        sum += int'(wide.w[i][j]);
      end
      `checkd(sum, wide.sums[i]);
    end
    foreach (wide.h[i]) begin
      automatic int sum = 0;
      foreach (wide.h[i][j]) begin
        if (!(wide.h[i][j] inside {[0 : 10], [999990 : 1000000]})) `stop;
        sum += int'(wide.h[i][j]);
      end
      `checkd(sum, 1000005);
    end
  end

  initial begin
    // Test: a rand total is as likely as the ways its row makes it up; the sums hold of elements
    // constrained at another index, and of a sum that wraps, whose rows may make it up wrapping
    automatic Totaled tot = new;
    automatic int randomize_result;
    automatic int counts[0:27];
    automatic int lows[8] = '{0, 7, 10, 12, 14, 16, 18, 21};  // Lowest total of each bin
    automatic int wrapped = 0;
    automatic real chi2 = 0.0;
    #10;
    for (int call = 0; call < 8; ++call) begin
      randomize_result = tot.randomize();
      `checkd(randomize_result, 1);
      foreach (tot.e[i]) begin
        automatic int sum = 0;
        foreach (tot.e[i][j]) begin
          if (tot.e[i][j] > 4'd9) `stop;
          sum += int'(tot.e[i][j]);
        end
        `checkd(sum, int'(tot.n[i]));
        ++counts[sum];
      end
      foreach (tot.o[i]) begin
        `checkd(int'(tot.o[i][0]) + int'(tot.o[i][1]) + int'(tot.o[i][2]), 13);
        if (tot.o[i][0] > 8'd4 || tot.o[i][1] > 8'd4) `stop;
      end
      foreach (tot.wr[i]) begin
        automatic int sum = int'(tot.wr[i][0]) + int'(tot.wr[i][1]) + int'(tot.wr[i][2]);
        `checkd(sum % 16, 5);
        if (sum > 15) ++wrapped;
      end
    end
    for (int b = 0; b < 8; ++b) begin
      automatic int hi = b < 7 ? lows[b+1] - 1 : 27;
      automatic real expected = 0.0;
      automatic int seen = 0;
      for (int v = lows[b]; v <= hi; ++v) begin
        expected += 8 * 30 * compositions(v, 3, 9) / 1000.0;
        seen += counts[v];
      end
      chi2 += (seen - expected) ** 2 / expected;
    end
    // Of chi-squared of 7 degrees of freedom, a value exceeded with a chance below 1e-6
    if (chi2 > 45.0) begin
      $write("%%Error: %s:%0d: chi2=%f\n", `__FILE__, `__LINE__, chi2);
      `stop;
    end
    if (wrapped < 8 * 24 / 4) begin
      $write("%%Error: %s:%0d: wrapped=%0d\n", `__FILE__, `__LINE__, wrapped);
      `stop;
    end
  end

  initial begin
    // Test: rows of a larger array, as the solver checks of the above are bounded (see .py)
    automatic FixRows #(160) fix = new;
    automatic Partial part = new;
    automatic int randomize_result;
    #7;
    randomize_result = part.randomize();
    `checkd(randomize_result, 1);
    `checkd(int'(part.p[0]) + int'(part.p[1]), 10);
    foreach (part.p[i]) if (part.p[i] >= 8'd10) `stop;
    `checkd(int'(part.q[0]) + int'(part.r[1]), 10);
    if (part.q[0] >= 8'd10 || part.r[1] >= 8'd10) `stop;
    randomize_result = fix.randomize();
    `checkd(randomize_result, 1);
    foreach (fix.d[i]) begin
      automatic int sum = 0;
      foreach (fix.d[i][j]) sum += int'(fix.d[i][j]);
      `checkd(sum, 48);
    end
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
