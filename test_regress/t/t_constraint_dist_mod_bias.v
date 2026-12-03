// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A dist picks a weight bucket or a value in a range without bias also for a total weight or
// range size near 2^64 (the relation to y selects the solver path)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constant weights summing to 3 * 2^62, half each
class ConstSum;
  rand bit [3:0] x;
  rand bit [3:0] y;
  constraint c {
    x dist {
      4'd0 := 64'h6000_0000_0000_0000,
      4'd1 := 64'h6000_0000_0000_0000
    };
    y == x;
  }
endclass

// The same, the weights not constant
class RtSum;
  rand bit [3:0] x;
  rand bit [3:0] y;
  bit [62:0] w = 63'h6000_0000_0000_0000;
  constraint c {
    x dist {
      4'd0 := w,
      4'd1 := w
    };
    y == x;
  }
endclass

// Runtime bounds over 3/4 of the 64-bit values, in two pieces: a third in each top quarter
class RtPieces;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [63:0] lo = 64'h0;
  bit [63:0] hi = 64'hbfff_ffff_ffff_ffff;
  constraint c {
    x dist {[lo : hi] :/ 1};
    y == x[3:0];
  }
endclass

// Runtime bounds over 3/8 of the values, in one piece: a third in each top eighth
class RtPiece;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [63:0] lo = 64'h0;
  bit [63:0] hi = 64'h5fff_ffff_ffff_ffff;
  constraint c {
    x dist {[lo : hi] :/ 1};
    y == x[3:0];
  }
endclass

// Constant bounds over 3/4 of the values: a third in each top quarter
class ConstRange;
  rand bit [63:0] x;
  rand bit [3:0] y;
  constraint c {
    x dist {[64'h0 : 64'hbfff_ffff_ffff_ffff] :/ 1};
    y == x[3:0];
  }
endclass

// Runtime bounds of a few values beside a constant range: drawn in place among the draws of
// the constraint, half in each range
class SmallSiblings;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [63:0] lo = 64'd0;
  bit [63:0] hi = 64'd9;
  constraint c {
    x dist {[lo : hi] :/ 1, [64'd100 : 64'd109] :/ 1};
    y == x[3:0];
  }
endclass

// Runtime bounds that are the same: a range of one value, drawn from as of constant bounds
class SameBounds;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [63:0] a = 64'd9;
  constraint c {
    x dist {[a : a] :/ 1, [64'd100 : 64'd109] :/ 1};
    y == x[3:0];
  }
endclass

module t;
  localparam int N = 1000;
  bit failed;

  // Fails above the chi-square of probability 0.000001 for k equally likely counts of N, so
  // that a sweep of many seeds fails by chance at most rarely, as a bias fails it far above
  task automatic check(string name, int counts[4], int k);
    real chi;
    real limit;
    chi = 0;
    for (int i = 0; i < 4; ++i) begin
      if (i < k) chi += (counts[i] - real'(N) / k) ** 2 / (real'(N) / k);
      else `checkd(counts[i], 0);
    end
    limit = k == 2 ? 23.93 : 27.64;
    if (chi >= limit) begin
      $write("%%Error: %s: chi-square %0.1f of counts %p\n", name, chi, counts);
      failed = 1;
    end
  endtask

  initial begin
    automatic ConstSum cs = new;
    automatic RtSum rs = new;
    automatic RtPieces rp = new;
    automatic RtPiece r1 = new;
    automatic ConstRange cr = new;
    automatic SmallSiblings ss = new;
    automatic SameBounds sb = new;
    int ok;
    int ccs[4];
    int crs[4];
    int crp[4];
    int cr1[4];
    int ccr[4];
    int css[4];
    int csb[4];
    for (int i = 0; i < N; ++i) begin
      ok = cs.randomize();
      `checkd(ok, 1);
      ++ccs[cs.x[1:0]];
      ok = rs.randomize();
      `checkd(ok, 1);
      ++crs[rs.x[1:0]];
      ok = rp.randomize();
      `checkd(ok, 1);
      ++crp[rp.x[63:62]];
      ok = r1.randomize();
      `checkd(ok, 1);
      ++cr1[r1.x[62:61]];
      ok = cr.randomize();
      `checkd(ok, 1);
      ++ccr[cr.x[63:62]];
      ok = ss.randomize();
      `checkd(ok, 1);
      `checkd(ss.x inside {[64'd0 : 64'd9], [64'd100 : 64'd109]}, 1);
      ++css[{1'b0, ss.x >= 64'd100}];
      ok = sb.randomize();
      `checkd(ok, 1);
      `checkd(sb.x == 64'd9 || sb.x inside {[64'd100 : 64'd109]}, 1);
      ++csb[{1'b0, sb.x >= 64'd100}];
    end
    check("constsum", ccs, 2);
    check("rtsum", crs, 2);
    check("rtpieces", crp, 3);
    check("rtpiece", cr1, 3);
    check("constrange", ccr, 3);
    check("smallsiblings", css, 2);
    check("samebounds", csb, 2);
    if (failed) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
