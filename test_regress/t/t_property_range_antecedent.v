// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A match of an antecedent ending in a ranged cycle delay starts the consequent, also on the
// first tick of the range (IEEE 1800-2023 16.12.7)
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  localparam int CYCLES = 4000;
  wire run = cyc < CYCLES;
  // At least five ticks apart, so attempts do not overlap
  wire d = run && crc[40] && crc[41] && !crc[42] && !crc[43] && !crc[44];
  // Not on two ticks in a row, so an attempt of a range of two ticks matches once at most
  wire b = run && crc[4] && !crc[5];
  wire a = run && (crc[8] || crc[9]);
  bit dh[CYCLES + 4], bh[CYCLES + 4], ah[CYCLES + 4];
  always @(posedge clk) begin
    dh[cyc] = d;
    bh[cyc] = b;
    ah[cyc] = a;
  end

  int fails[4][CYCLES + 4];
  assert property (@(posedge clk) (d ##[1:2] b) |-> a)
  else ++fails[0][$sampled(cyc)];
  assert property (@(posedge clk) (d ##1 1 ##[0:1] b) |-> a)
  else ++fails[1][$sampled(cyc)];
  assert property (@(posedge clk) (d ##[1:2] b) |=> a)
  else ++fails[2][$sampled(cyc)];
  assert property (@(posedge clk) (d ##[0:1] b) |-> a)
  else ++fails[3][$sampled(cyc)];

  wire first = cyc == 0;
  // A join of an operand of several ticks is not known matched on the first tick of the range,
  // so has each match start the consequent once, here of one attempt
  wire [11:0] oav = 12'b010000101111;
  wire oa = cyc < 12 && oav[cyc];
  wire [11:0] obv = 12'b011011001010;
  wire ob = cyc < 12 && obv[cyc];
  wire [11:0] ocv = 12'b000011110111;
  wire oc = cyc < 12 && ocv[cyc];
  wire [11:0] oev = 12'b110010000001;
  wire oe = cyc < 12 && oev[cyc];
  int failsOr = 0;
  assert property (@(posedge clk) ((((oa && first) ##1 ob) or(oc && first)) ##[1:2] ob) |-> oe)
  else ++failsOr;
  wire [11:0] nav = 12'b101111101111;
  wire na = cyc < 12 && nav[cyc];
  wire [11:0] nbv = 12'b110001010011;
  wire nb = cyc < 12 && nbv[cyc];
  wire [11:0] ncv = 12'b010011011100;
  wire nc = cyc < 12 && ncv[cyc];
  wire [11:0] ndv = 12'b000010101001;
  wire nd = cyc < 12 && ndv[cyc];
  int failsAnd = 0;
  assert property (@(posedge clk) ((((na && first) ##1 nb) and nc) ##[1:2] nd) |-> 0)
  else ++failsAnd;
  wire [11:0] wav = 12'b100011000000;
  wire wa = cyc < 12 && wav[cyc];
  wire [11:0] wbv = 12'b101001110011;
  wire wb = cyc < 12 && wbv[cyc];
  wire [11:0] wcv = 12'b000100110110;
  wire wc = cyc < 12 && wcv[cyc];
  wire [11:0] wdv = 12'b011111100001;
  wire wd = cyc < 12 && wdv[cyc];
  int failsWithin = 0;
  assert property (@(posedge clk) ((wa within ((wb && first) ##1 wc)) ##[1:2] wd) |-> 0)
  else ++failsWithin;
  // An antecedent whose throughout fails on its only tick does not match
  int failsThrough = 0;
  assert property (@(posedge clk) ((!first throughout first) ##[0:3] first) |-> 0)
  else ++failsThrough;

  initial begin
    int exp[4][CYCLES + 4];
    int nexp[4];
    repeat (CYCLES + 4) @(negedge clk);
    for (int s = 0; s < CYCLES; ++s) begin
      if (!dh[s]) continue;
      for (int k = 1; k <= 2; ++k) begin
        if (bh[s+k] && !ah[s+k]) begin
          ++exp[0][s+k];
          ++exp[1][s+k];
        end
        if (bh[s+k] && !ah[s+k+1]) exp[2][s+k+1] += 1;
      end
      for (int k = 0; k <= 1; ++k) if (bh[s+k] && !ah[s+k]) exp[3][s+k] += 1;
    end
    for (int r = 0; r < 4; ++r) begin
      for (int t = 0; t < CYCLES + 4; ++t) begin
        if (fails[r][t] !== exp[r][t]) $write("row %0d tick %0d\n", r, t);
        `checkd(fails[r][t], exp[r][t]);
        nexp[r] += exp[r][t];
      end
      `checkd(nexp[r] > 0, 1'b1);
    end
    `checkd(failsThrough, 0);
    `checkd(failsOr, 1);
    `checkd(failsAnd, 0);
    `checkd(failsWithin, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
