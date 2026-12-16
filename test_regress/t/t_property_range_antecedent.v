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
  localparam int CYCLES = 1000;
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

  int fails[3][CYCLES + 4];
  assert property (@(posedge clk) (d ##[1:2] b) |-> a)
  else ++fails[0][$sampled(cyc)];
  assert property (@(posedge clk) (d ##1 1 ##[0:1] b) |-> a)
  else ++fails[1][$sampled(cyc)];
  assert property (@(posedge clk) (d ##[1:2] b) |=> a)
  else ++fails[2][$sampled(cyc)];

  // An antecedent whose throughout fails on its only tick does not match
  wire first = cyc == 0;
  int failsThrough = 0;
  assert property (@(posedge clk) ((!first throughout first) ##[0:3] first) |-> 0)
  else ++failsThrough;

  initial begin
    int exp[3][CYCLES + 4];
    int nexp[3];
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
    end
    for (int r = 0; r < 3; ++r) begin
      for (int t = 0; t < CYCLES + 4; ++t) begin
        if (fails[r][t] !== exp[r][t]) $write("row %0d tick %0d\n", r, t);
        `checkd(fails[r][t], exp[r][t]);
        nexp[r] += exp[r][t];
      end
      `checkd(nexp[r] > 0, 1'b1);
    end
    `checkd(failsThrough, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
