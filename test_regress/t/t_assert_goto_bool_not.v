// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A Boolean '!' heading a consequent (IEEE 1800-2023 11.4.7) is part of a Boolean property, not a
// property 'not' (16.12.3), so it does not change how the attempts are counted: after a goto
// repetition antecedent, attempts waiting together fail each once (16.12.7), and a cover runs its
// pass statement once for each attempt succeeding nonvacuously (16.14.3). Each tick's count is
// checked against a model of each attempt.

`define stop $stop
`define checkd(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0);

module t (
    input clk
);
  localparam int LAST = 200;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire x = crc[3] & crc[7];
  wire y = crc[13] & crc[19];
  wire z = crc[29] | crc[37];
  wire nx = !x;
  wire nz = !z;

  int got[6][LAST + 2], exp[6][LAST + 2];
  // verilog_format: off
  assert property (@(posedge clk) x ##1 y [-> 1] |-> !z) else if ($sampled(cyc) <= LAST) ++got[0][$sampled(cyc)];
  assert property (@(posedge clk) x ##1 y [-> 1] |=> !z) else if ($sampled(cyc) <= LAST) ++got[1][$sampled(cyc)];
  assert property (@(posedge clk) !nx ##1 y [-> 1] |-> !nz) else if ($sampled(cyc) <= LAST) ++got[2][$sampled(cyc)];
  assert property (@(posedge clk) x ##1 y [-> 2] |-> !(z && x)) else if ($sampled(cyc) <= LAST) ++got[3][$sampled(cyc)];
  cover property (@(posedge clk) x ##1 y [-> 1] |-> !z) if ($sampled(cyc) <= LAST) ++got[4][$sampled(cyc)];
  cover property (@(posedge clk) !nx ##1 y [-> 1] |-> !nz) if ($sampled(cyc) <= LAST) ++got[5][$sampled(cyc)];
  // verilog_format: on

  // Model: the attempt of tick k waits from k + 1 for the first (or second) y
  int seen[LAST + 2], nseen[LAST + 2];
  bit live[LAST + 2], live3[LAST + 2], pend[LAST + 2];
  always @(posedge clk) begin
    if (cyc <= LAST) begin
      // The '|=>' consequents of the matches on the previous tick
      for (int k = 0; k < cyc; ++k) if (pend[k] && z) ++exp[1][cyc];
      for (int k = 0; k < cyc; ++k) pend[k] = 0;
      for (int k = 0; k < cyc; ++k) begin
        if (live[k] && y) begin
          live[k] = 0;
          if (z) ++exp[0][cyc];
          // !nz is z
          if (!z) ++exp[2][cyc];
          // Nonvacuous successes
          if (!z) ++exp[4][cyc];
          if (z) ++exp[5][cyc];
          pend[k] = 1;
        end
        if (live3[k] && y && ++nseen[k] == 2) begin
          live3[k] = 0;
          if (z && x) ++exp[3][cyc];
        end
      end
      live[cyc] = x;
      live3[cyc] = x;
      nseen[cyc] = 0;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == LAST + 1) begin
      int total[6];
      for (int i = 0; i < 6; ++i) begin
        total[i] = 0;
        for (int t = 0; t <= LAST; ++t) begin
          `checkd(got[i][t], exp[i][t]);
          total[i] += exp[i][t];
        end
      end
      `checkd(total[0], 31);
      `checkd(total[1], 36);
      `checkd(total[2], 13);
      `checkd(total[3], 5);
      `checkd(total[4], 13);
      `checkd(total[5], 31);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
