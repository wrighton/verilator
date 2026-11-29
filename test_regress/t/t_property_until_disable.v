// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A disable iff cancels the attempts of an until property started before it (IEEE 1800-2023
// 16.12.1, 16.12.12): a cancelled attempt neither passes nor fails. Checked tick by tick against
// a procedural model of each attempt.

module t;
  localparam int CYCLES = 120;

  logic clk = 1'b0;
  initial forever #5 clk = ~clk;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire p = crc[0] | crc[1];
  wire q = crc[4] & crc[5];
  wire rst = crc[8] & crc[9] & crc[10];

  bit hp[CYCLES], hq[CYCLES], hrst[CYCLES];
  int fails[4][CYCLES];
  int passes[4][CYCLES];

  assert property (@(posedge clk) disable iff (rst) p until q) passes[0][$sampled(cyc)]++;
  else fails[0][$sampled(cyc)]++;
  assert property (@(posedge clk) disable iff (rst) p until_with q) passes[1][$sampled(cyc)]++;
  else fails[1][$sampled(cyc)]++;
  assert property (@(posedge clk) disable iff (rst) p s_until q) passes[2][$sampled(cyc)]++;
  else if ($sampled(cyc) < CYCLES) fails[2][$sampled(cyc)]++;
  assert property (@(posedge clk) disable iff (rst) p s_until_with q) passes[3][$sampled(cyc)]++;
  else if ($sampled(cyc) < CYCLES) fails[3][$sampled(cyc)]++;

  always @(posedge clk) begin
    hp[cyc] = p;
    hq[cyc] = q;
    hrst[cyc] = rst;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES - 1) begin
      int expFails[4][CYCLES];
      int expPasses[4][CYCLES];
      int nfails[4];
      int npasses[4];
      int ncancelled;
      // Each attempt of `p until q` (r = 0) and `p until_with q` (r = 1); the strong forms
      // resolve on the same ticks, and their attempts still pending at the end are not counted
      for (int r = 0; r < 2; ++r) begin
        for (int s = 0; s < CYCLES - 1; ++s) begin
          if (hrst[s]) continue;
          for (int t = s; t < CYCLES - 1; ++t) begin
            if (t > s && hrst[t]) begin
              if (r == 0) ++ncancelled;
              break;
            end
            if (r == 1 && !hp[t]) begin
              ++expFails[r][t];
              break;
            end
            if (hq[t]) begin
              ++expPasses[r][t];
              break;
            end
            if (!hp[t]) begin
              ++expFails[r][t];
              break;
            end
          end
        end
      end
      for (int i = 0; i < CYCLES - 1; ++i) begin
        for (int r = 0; r < 4; ++r) begin
          `checkd(fails[r][i], expFails[r % 2][i]);
          `checkd(passes[r][i], expPasses[r % 2][i]);
          nfails[r] += expFails[r % 2][i];
          npasses[r] += expPasses[r % 2][i];
        end
      end
      // Each kind of resolution is exercised, and attempts are cancelled
      for (int r = 0; r < 4; ++r) begin
        `checkd(nfails[r] > 0, 1'b1);
        `checkd(npasses[r] > 0, 1'b1);
      end
      `checkd(ncancelled > 0, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
