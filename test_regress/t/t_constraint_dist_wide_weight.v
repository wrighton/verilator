// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Dist weights wider than 64 bits, constant or not, weigh with all their bits on the solver
// path, which the relation to y selects

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Weights not constant, weighing 1 against 3 only above bit 128
class WideWeights;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [191:0] wa = 192'h1 << 130;
  bit [191:0] wb = 192'h3 << 130;
  constraint c {
    x dist {
      64'd0 := wa,
      64'd1 := wb
    };
    y == x[3:0];
  }
endclass

// The same, constant
class WideConstWeights;
  rand bit [63:0] x;
  rand bit [3:0] y;
  constraint c {
    x dist {
      64'd0 := 192'h4_0000_0000_0000_0000_0000_0000_0000_0000,
      64'd1 := 192'hc_0000_0000_0000_0000_0000_0000_0000_0000
    };
    y == x[3:0];
  }
endclass

// Weights of odd widths: 65 bits not constant, 95 bits constant
class OddWeights;
  rand bit [63:0] x;
  rand bit [3:0] y;
  bit [64:0] wa = 65'h1 << 62;
  bit [64:0] wb = 65'h3 << 62;
  constraint c {
    x dist {
      64'd0 := wa,
      64'd1 := wb
    };
    y == x[3:0];
  }
endclass

class OddConstWeights;
  rand bit [63:0] x;
  rand bit [3:0] y;
  constraint c {
    x dist {
      64'd0 := 95'h1000_0000_0000_0000_0000_0000,
      64'd1 := 95'h3000_0000_0000_0000_0000_0000
    };
    y == x[3:0];
  }
endclass

module t;
  localparam int N = 1000;
  bit failed;

  // Fails above the chi-square of probability 0.000001 that 1 of N is drawn with probability
  // 3/4, so that a sweep of many seeds fails by chance at most rarely, as a bias fails it far
  // above
  task automatic check(string name, int ones);
    real chi;
    chi = (ones - N * 0.75) ** 2 / (N * 0.75) + (ones - N * 0.75) ** 2 / (N * 0.25);
    if (chi >= 23.93) begin
      $write("%%Error: %s: chi-square %0.1f of %0d ones\n", name, chi, ones);
      failed = 1;
    end
  endtask

  initial begin
    automatic WideWeights ww = new;
    automatic WideConstWeights wc = new;
    automatic OddWeights ow = new;
    automatic OddConstWeights oc = new;
    int ok;
    int nww;
    int nwc;
    int now;
    int noc;
    for (int i = 0; i < N; ++i) begin
      ok = ww.randomize();
      `checkd(ok, 1);
      `checkd(ww.x <= 64'd1, 1'b1);
      nww += int'(ww.x[0]);
      ok = wc.randomize();
      `checkd(ok, 1);
      `checkd(wc.x <= 64'd1, 1'b1);
      nwc += int'(wc.x[0]);
      ok = ow.randomize();
      `checkd(ok, 1);
      `checkd(ow.x <= 64'd1, 1'b1);
      now += int'(ow.x[0]);
      ok = oc.randomize();
      `checkd(ok, 1);
      `checkd(oc.x <= 64'd1, 1'b1);
      noc += int'(oc.x[0]);
    end
    check("wideweights", nww);
    check("wideconstweights", nwc);
    check("oddweights", now);
    check("oddconstweights", noc);
    if (failed) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
