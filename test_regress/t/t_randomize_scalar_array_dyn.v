// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Rand arrays of dynamic arrays and queues, and of fixed-size arrays of them, declared element
// by element at the sizes they are solved for: each element is constrained to its own value,
// which writing back an element to another's place would break
class Shapes;
  rand bit [6:0] dd[][];
  rand bit [32:0] qd[$][];
  rand bit [62:0] fd[3:1][];
  rand bit [14:0] df[][2:0];
  rand int unsigned n;
  constraint c_dd {
    dd.size() == 4;
    foreach (dd[i]) dd[i].size() == i + 1;
    foreach (dd[i, j]) dd[i][j] == 7'(i * 10 + j);
  }
  constraint c_qd {
    n inside {[2 : 5]};
    qd.size() == n;
    foreach (qd[i]) qd[i].size() == 3 - i % 2;
    foreach (qd[i]) foreach (qd[i][j]) qd[i][j] == 33'h1_0000_0000 + 33'(i * 3 + j);
  }
  constraint c_fd {foreach (fd[i, j]) fd[i][j] == 63'(i * 100 + j);}
  function new();
    foreach (fd[i]) fd[i] = new[i];
  endfunction
  constraint c_df {
    df.size() == 3;
    foreach (df[i, j]) df[i][j] == 15'(i * 7 + j);
  }
endclass

// Rows of sizes of their own, each summing to its own rand total, and a dynamic array summed
// whole
class Sums;
  int sizes[];
  rand bit [6:0] rows[][];
  rand int unsigned totals[];
  rand bit [4:0] v[];
  constraint c_rows {
    rows.size() == sizes.size();
    totals.size() == sizes.size();
    foreach (rows[f]) rows[f].size() == sizes[f];
    foreach (rows[f, l]) rows[f][l] inside {[1 : 20]};
    foreach (totals[f]) rows[f].sum() with (32'(item)) == totals[f];
  }
  constraint c_v {
    v.size() == 40;
    foreach (v[i]) v[i] <= 5'd24;
    v.sum() with (32'(item)) == 480;
  }
  rand bit [7:0] p[];
  constraint c_p {
    p.size() == 10;
    foreach (p[i]) p[i] < 8'd20;
    p.sum() == 8'd100;
  }
  rand bit [3:0] x[$];
  constraint c_x {
    x.size() == 6;
    x.xor() == 4'ha;
    x.product() with (32'(item)) != 0;
  }
endclass

// An array of arrays of dynamic size in a uniqueness group stays an SMT array
class Unique;
  rand bit [7:0] u[][];
  constraint c {
    foreach (u[i, j]) u[i][j] < 8'd100;
    unique {u[0][0], u[1][0], u[2][0]};
  }
  function new();
    u = new[3];
    foreach (u[i]) u[i] = new[2];
  endfunction
endclass

// A row of an array of arrays selected from the back, then an element of it, keeps the array an
// SMT array
class BackRow;
  rand bit [7:0] qq[$][$];
  constraint c {
    qq.size() == 3;
    foreach (qq[i]) qq[i].size() == 2;
    foreach (qq[i, j]) qq[i][j] < 8'd50;
    qq[$][0] == 8'd5;
    qq[$-1][1] == 8'd6;
  }
endclass

// Fixed-size arrays solved with a dynamic array a reduction reads stay SMT arrays, as does it
class Beside;
  rand bit [15:0] f[8];
  rand bit [7:0] d[];
  constraint c {
    d.size() == 4;
    foreach (f[i]) f[i] < 16'd100;
    f.sum() with (32'(item)) == 400;
    d.sum() with (32'(item)) == 40;
  }
endclass

// A dynamic array a reduction reads in a class of a hierarchy keeps whole the fixed-size arrays
// of its bases and derived classes, and so then stays whole too
class Base;
  rand bit [7:0] bf[2];
  constraint c_bf {foreach (bf[i]) bf[i] < 8'd10;}
endclass

class Middle extends Base;
  rand bit [7:0] md[];
  constraint c_md {
    md.size() == 3;
    foreach (md[i]) md[i] < 8'd10;
    md.sum() with (int'(item)) == 12;
  }
endclass

class Leaf extends Middle;
  rand bit [7:0] lf[2];
  constraint c_lf {foreach (lf[i]) lf[i] > 8'd200;}
endclass

// An array of rows of a dynamic level that the constraints of a derived class read
class RowsBase;
  rand bit [6:0] fa[2][];
  rand bit [6:0] x;
  constraint c_x {x < 7'd100;}
  function new();
    foreach (fa[i]) fa[i] = new[2];
  endfunction
endclass

class RowsDerived extends RowsBase;
  constraint c_fa {foreach (fa[i, j]) fa[i][j] == 7'(10 + i);}
endclass

// Of a holder of such an object, solved with it, the fixed-size arrays stay whole
class RowsHolder;
  rand RowsDerived rd;
  rand bit [7:0] hg[2];
  constraint c_hg {foreach (hg[i]) hg[i] < 8'd10;}
  function new();
    rd = new;
  endfunction
endclass

// An array also selected at an index the solver gives stays an SMT array
class Whole;
  rand bit [7:0] w[][];
  rand int unsigned k;
  constraint c {
    w.size() == 3;
    foreach (w[i]) w[i].size() == 2;
    foreach (w[i, j]) w[i][j] < 8'd100;
    k < 3;
    w[k][1] == 8'd7;
  }
endclass

module t;
  // Of 'parts' values of 0 to 'most', the number of ways of making up 'total'
  function automatic real compositions(int total, int parts, int most);
    real counts[0:1023];
    real next[0:1023];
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
    // Test: each element is in its place, for each shape
    automatic Shapes s = new;
    automatic int randomize_result;
    for (int call = 0; call < 3; ++call) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      `checkd(s.dd.size(), 4);
      foreach (s.dd[i, j]) `checkd(s.dd[i][j], 7'(i * 10 + j));
      foreach (s.dd[i]) `checkd(s.dd[i].size(), i + 1);
      `checkd(s.qd.size(), s.n);
      foreach (s.qd[i]) `checkd(s.qd[i].size(), 3 - i % 2);
      foreach (s.qd[i, j]) `checkd(s.qd[i][j], 33'h1_0000_0000 + 33'(i * 3 + j));
      foreach (s.fd[i]) `checkd(s.fd[i].size(), i);
      foreach (s.fd[i, j]) `checkd(s.fd[i][j], 63'(i * 100 + j));
      `checkd(s.df.size(), 3);
      foreach (s.df[i, j]) `checkd(s.df[i][j], 15'(i * 7 + j));
    end
  end

  initial begin
    // Test: the sums hold, and the values of a dynamic array summed whole are a uniform draw
    // of the compositions of its sum, within the elements' range
    automatic Sums s = new;
    automatic int randomize_result;
    automatic int counts[0:31];
    automatic int lows[7] = '{0, 4, 7, 10, 13, 16, 20};  // Lowest value of each bin
    automatic real chi2 = 0.0;
    #1;
    s.sizes = new[30];
    foreach (s.sizes[f]) s.sizes[f] = 1 + f % 7;
    for (int call = 0; call < 8; ++call) begin
      automatic int sum = 0;
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      foreach (s.rows[f]) begin
        automatic int row = 0;
        `checkd(s.rows[f].size(), s.sizes[f]);
        foreach (s.rows[f][l]) begin
          if (s.rows[f][l] < 7'd1 || s.rows[f][l] > 7'd20) `stop;
          row += int'(s.rows[f][l]);
        end
        `checkd(row, s.totals[f]);
      end
      `checkd(s.v.size(), 40);
      foreach (s.v[i]) begin
        if (s.v[i] > 5'd24) `stop;
        sum += int'(s.v[i]);
        ++counts[s.v[i]];
      end
      `checkd(sum, 480);
      sum = 0;
      foreach (s.p[i]) begin
        if (s.p[i] >= 8'd20) `stop;
        sum += int'(s.p[i]);
      end
      `checkd(sum, 100);
      `checkd(s.x.xor(), 4'ha);
      if (s.x.product() with (32'(item)) == 0) `stop;
    end
    for (int b = 0; b < 7; ++b) begin
      automatic int hi = b < 6 ? lows[b+1] - 1 : 24;
      automatic real expected = 0.0;
      automatic int seen = 0;
      for (int v = lows[b]; v <= hi; ++v) begin
        expected += 8 * 40 * compositions(480 - v, 39, 24) / compositions(480, 40, 24);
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
    // Test: an array of arrays in a uniqueness group
    automatic Unique u = new;
    automatic int randomize_result;
    #3;
    randomize_result = u.randomize();
    `checkd(randomize_result, 1);
    if (u.u[0][0] == u.u[1][0] || u.u[0][0] == u.u[2][0] || u.u[1][0] == u.u[2][0]) `stop;
  end

  initial begin
    // Test: a row selected from the back, and arrays solved with a reduced dynamic array
    automatic BackRow b = new;
    automatic Beside bs = new;
    automatic int randomize_result;
    automatic int sum;
    #2;
    randomize_result = b.randomize();
    `checkd(randomize_result, 1);
    `checkd(b.qq[2][0], 8'd5);
    `checkd(b.qq[1][1], 8'd6);
    foreach (b.qq[i, j]) if (b.qq[i][j] >= 8'd50) `stop;
    randomize_result = bs.randomize();
    `checkd(randomize_result, 1);
    sum = 0;
    foreach (bs.f[i]) begin
      if (bs.f[i] >= 16'd100) `stop;
      sum += int'(bs.f[i]);
    end
    `checkd(sum, 400);
    `checkd(int'(bs.d[0]) + int'(bs.d[1]) + int'(bs.d[2]) + int'(bs.d[3]), 40);
  end

  initial begin
    // Test: classes of a hierarchy
    automatic Leaf lf = new;
    automatic RowsDerived rd = new;
    automatic RowsHolder rh = new;
    automatic int randomize_result;
    #3;
    randomize_result = lf.randomize();
    `checkd(randomize_result, 1);
    foreach (lf.bf[i]) if (lf.bf[i] >= 8'd10) `stop;
    foreach (lf.lf[i]) if (lf.lf[i] <= 8'd200) `stop;
    `checkd(lf.md.size(), 3);
    `checkd(int'(lf.md[0]) + int'(lf.md[1]) + int'(lf.md[2]), 12);
    randomize_result = rd.randomize();
    `checkd(randomize_result, 1);
    foreach (rd.fa[i, j]) `checkd(rd.fa[i][j], 7'(10 + i));
    if (rd.x >= 7'd100) `stop;
    randomize_result = rh.randomize();
    `checkd(randomize_result, 1);
    foreach (rh.hg[i]) if (rh.hg[i] >= 8'd10) `stop;
    foreach (rh.rd.fa[i, j]) `checkd(rh.rd.fa[i][j], 7'(10 + i));
  end

  initial begin
    // Test: an array also selected at an index the solver gives
    automatic Whole w = new;
    automatic int randomize_result;
    #4;
    randomize_result = w.randomize();
    `checkd(randomize_result, 1);
    foreach (w.w[i, j]) if (w.w[i][j] >= 8'd100) `stop;
    `checkd(w.w[w.k][1], 8'd7);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
