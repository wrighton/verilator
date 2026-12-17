// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover property covers an attempt once, at its first match (IEEE 1800-2023 16.14.3), also
// of an 'or' whose operands match the attempt on different ticks, or in a ranged delay, as a
// sequence or as the consequent of an implication, whose pass statement runs on a vacuous
// success too. Each tick's count is checked against the attempts first matching on it, and of
// an implication those succeeding vacuously on it.
module t (
    input clk
);
  localparam int END = 90;
  localparam int ROWS = 9;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] & crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] & crc[25];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4];
  int got[ROWS][END + 1];
  cover property (@(posedge clk) disable iff (cyc > END) (a ##[1:2] b) or (a ##[2:3] d))
    ++got[0][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b) or (a ##2 c))
    ++got[1][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) (a ##1 b) or (c ##1 d))
    ++got[2][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) (a ##[1:3] b) or c)
    ++got[3][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) a ##1 ((b ##1 c) or d))
    ++got[4][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) ((a ##1 b) or (a ##2 c)) ##1 d)
    ++got[5][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) a |-> (##1 b) or (##2 c))
    ++got[6][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) a |=> (b ##[0:1] c) or d)
    ++got[7][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) a ##1 b |-> (c ##1 d) or (##1 a))
    ++got[8][$sampled(cyc)];

  always @(posedge clk) begin
    if (cyc < END + 4) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 3) begin
      int exp[ROWS][END + 1];
      int total[ROWS];
      // The tick of the first match of each attempt, if any by the last enabled tick
      for (int s = 0; s <= END; ++s) begin
        int f[ROWS];
        f = '{default: -1};
        if (ha[s] && hb[s+1]) f[0] = s + 1;
        else if (ha[s] && (hb[s+2] || hd[s+2])) f[0] = s + 2;
        else if (ha[s] && hd[s+3]) f[0] = s + 3;
        if (ha[s] && hb[s+1]) f[1] = s + 1;
        else if (ha[s] && hc[s+2]) f[1] = s + 2;
        if ((ha[s] && hb[s+1]) || (hc[s] && hd[s+1])) f[2] = s + 1;
        if (hc[s]) f[3] = s;
        else if (ha[s] && hb[s+1]) f[3] = s + 1;
        else if (ha[s] && hb[s+2]) f[3] = s + 2;
        else if (ha[s] && hb[s+3]) f[3] = s + 3;
        if (ha[s] && hd[s+1]) f[4] = s + 1;
        else if (ha[s] && hb[s+1] && hc[s+2]) f[4] = s + 2;
        if (ha[s] && hb[s+1] && hd[s+2]) f[5] = s + 2;
        else if (ha[s] && hc[s+2] && hd[s+3]) f[5] = s + 3;
        if (ha[s] && hb[s+1]) f[6] = s + 1;
        else if (ha[s] && hc[s+2]) f[6] = s + 2;
        if (ha[s] && (hd[s+1] || (hb[s+1] && hc[s+1]))) f[7] = s + 1;
        else if (ha[s] && hb[s+1] && hc[s+2]) f[7] = s + 2;
        if (ha[s] && hb[s+1] && (ha[s+2] || (hc[s+1] && hd[s+2]))) f[8] = s + 2;
        for (int r = 0; r < ROWS; ++r) if (f[r] >= 0 && f[r] <= END) ++exp[r][f[r]];
        if (!ha[s]) begin
          ++exp[6][s];
          ++exp[7][s];
          ++exp[8][s];
        end else if (!hb[s+1] && s + 1 <= END) begin
          ++exp[8][s+1];
        end
      end
      total = '{default: 0};
      for (int r = 0; r < ROWS; ++r) begin
        for (int k = 0; k <= END; ++k) begin
          `checkd(got[r][k], exp[r][k]);
          total[r] += exp[r][k];
        end
        // Each row covers attempts
        if (total[r] == 0) `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
