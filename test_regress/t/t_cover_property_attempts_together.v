// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover property runs its pass statement once for each attempt succeeding (IEEE 1800-2023
// 16.14.3), also for attempts waiting together in a goto repetition and succeeding on one tick,
// and for attempts of a ranged delay succeeding on one tick; ##[m:m] is ##m (16.9.2). So does a
// cover of an implication with a goto repetition antecedent, once for each attempt succeeding
// nonvacuously (16.12.7). Each tick's count is checked against a model of each attempt.
module t (
    input clk
);
  localparam int LAST = 100;
  localparam int MAXA = 128;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[5];
  wire b = crc[9] & crc[11];
  wire c = crc[13] | crc[14];
  wire dis = crc[20] & crc[23] & crc[27];

  int got[8][LAST + 2], exp[8][LAST + 2];
  cover property (@(posedge clk) a ##1 b [-> 2])
    if ($sampled(cyc) <= LAST) ++got[0][$sampled(cyc)];
  cover property (@(posedge clk) a ##2 b [-> 1] ##1 c)
    if ($sampled(cyc) <= LAST) ++got[1][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (dis) a ##1 b [-> 2])
    if ($sampled(cyc) <= LAST) ++got[2][$sampled(cyc)];
  cover property (@(posedge clk) a ##[1:2] b)
    if ($sampled(cyc) <= LAST) ++got[3][$sampled(cyc)];
  cover property (@(posedge clk) a ##[1:1] b [-> 2])
    if ($sampled(cyc) <= LAST) ++got[4][$sampled(cyc)];
  cover property (@(posedge clk) a ##[0:0] b [-> 2])
    if ($sampled(cyc) <= LAST) ++got[5][$sampled(cyc)];
  cover property (@(posedge clk) b [-> 1] |=> c)
    if ($sampled(cyc) <= LAST) ++got[6][$sampled(cyc)];
  cover property (@(posedge clk) a ##1 b [-> 1] |-> c)
    if ($sampled(cyc) <= LAST) ++got[7][$sampled(cyc)];

  // Per attempt: occurrences of b counted, the tick b was seen for the second property, live
  int nb[6][MAXA], seen[MAXA];
  bit live[6][MAXA];
  always @(posedge clk) begin
    if (cyc < MAXA && a) begin
      for (int i = 0; i < 6; ++i) live[i][cyc] = !(i == 2 && dis);
      seen[cyc] = -1;
      // a ##[0:0] b [-> 2]: the first b may be on the tick of a
      if (b) nb[5][cyc] = 1;
    end
    for (int k = 0; k < cyc && k < MAXA; ++k) begin
      // a ##1 b [-> 2], also under disable iff (dis), and as a ##[1:1] b [-> 2] or with ##[0:0]
      for (int i = 0; i < 6; ++i) begin
        if (i == 1 || i == 3) continue;
        if (live[i][k] && i == 2 && dis) live[i][k] = 0;
        if (live[i][k] && b && ++nb[i][k] == 2) begin
          if (cyc <= LAST) ++exp[i][cyc];
          live[i][k] = 0;
        end
      end
      // a ##2 b [-> 1] ##1 c
      if (live[1][k]) begin
        if (seen[k] >= 0) begin
          if (c && cyc <= LAST) ++exp[1][cyc];
          live[1][k] = 0;
        end else if (cyc >= k + 2 && b) begin
          seen[k] = cyc;
        end
      end
      // a ##[1:2] b, once per attempt at its first match
      if (live[3][k]) begin
        if (b) begin
          if (cyc <= LAST) ++exp[3][cyc];
          live[3][k] = 0;
        end else if (cyc == k + 2) begin
          live[3][k] = 0;
        end
      end
    end
  end

  // b [-> 1] |=> c from every tick, and a ##1 b [-> 1] |-> c: their nonvacuous successes
  bit live6[MAXA], pend6[MAXA], live7[MAXA];
  always @(posedge clk) begin
    for (int k = 0; k < cyc && k < MAXA; ++k) begin
      if (pend6[k]) begin
        if (c && cyc <= LAST) ++exp[6][cyc];
        pend6[k] = 0;
      end
    end
    if (cyc < MAXA) begin
      live6[cyc] = 1;
      live7[cyc] = a;
    end
    for (int k = 0; k <= cyc && k < MAXA; ++k) begin
      if (live6[k] && b) begin
        live6[k] = 0;
        pend6[k] = 1;
      end
      if (k < cyc && live7[k] && b) begin
        live7[k] = 0;
        if (c && cyc <= LAST) ++exp[7][cyc];
      end
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == LAST + 10) begin
      int total[8];
      int together;
      together = 0;
      for (int i = 0; i < 8; ++i) begin
        total[i] = 0;
        for (int k = 0; k <= LAST; ++k) begin
          `checkd(got[i][k], exp[i][k]);
          total[i] += exp[i][k];
          if (exp[i][k] > 1) ++together;
        end
      end
      // Attempts succeeding, and ticks with several, so each check above is exercised
      `checkd(total[0], 72);
      `checkd(total[1], 35);
      `checkd(total[2], 25);
      `checkd(total[3], 34);
      `checkd(total[4], 72);
      `checkd(total[5], 72);
      `checkd(total[6], 45);
      `checkd(total[7], 55);
      `checkd(together, 101);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
