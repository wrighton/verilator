// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// A negated accept_on fails for each attempt its operand accepts or matches, also attempts
// accepted on one tick (IEEE 1800-2023 16.12.3, 16.12.14), and passes for each attempt its
// operand fails: passes and failures of each attempt on each tick against a model

module t (
    input clk
);
  localparam int END = 120;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[3] | crc[9];
  wire b = crc[13] | crc[19];
  wire e = crc[21] & crc[2];
  bit ha[END + 4], hb[END + 4], he[END + 4];

  int gotf[6][END + 4], expf[6][END + 4], gotp[6][END + 4], expp[6][END + 4];
  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) not (sync_accept_on (e) (a ##1 b)))
    ++gotp[0][$sampled(cyc)]; else ++gotf[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) not (accept_on (e) (a ##1 b)))
    ++gotp[1][$sampled(cyc)]; else ++gotf[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) not (sync_accept_on (e) (a ##2 b)))
    ++gotp[2][$sampled(cyc)]; else ++gotf[2][$sampled(cyc)];
  // Known limit: with a repetition in the body, attempts failing together fail once
  assert property (@(posedge clk) disable iff (cyc > END) not (sync_accept_on (e) (a [*2])))
    else ++gotf[3][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) not (sync_accept_on (e) (a ##1 b [*2])))
    else ++gotf[4][$sampled(cyc)];
  // A body of one tick, a fusion
  assert property (@(posedge clk) disable iff (cyc > END) not (sync_accept_on (e) (a ##0 b)))
    else ++gotf[5][$sampled(cyc)];
  // verilog_format: on

  always @(posedge clk) begin
    if (cyc < END + 4) begin
      ha[cyc] = a;
      hb[cyc] = b;
      he[cyc] = e;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 2) begin
      automatic int total = 0, together = 0, passes = 0;
      for (int s = 0; s < END - 2; ++s) begin
        if (he[s] || (ha[s] && hb[s])) ++expf[5][s];
        // a [*2]: two ticks of a; a ##1 b [*2]: a, then two ticks of b
        for (int t = s; t <= s + 1; ++t) begin
          if (he[t] || (t == s + 1 && ha[t])) begin
            ++expf[3][t];
            break;
          end
          if (!ha[t]) break;
        end
        for (int t = s; t <= s + 2; ++t) begin
          if (he[t] || (t == s + 2 && hb[t])) begin
            ++expf[4][t];
            break;
          end
          if (t == s ? !ha[t] : !hb[t]) break;
        end
        for (int i = 0; i < 3; ++i) begin
          automatic int k = i == 2 ? 2 : 1;
          for (int t = s; t <= s + k; ++t) begin
            if (he[t]) begin
              ++expf[i][t];
              break;
            end
            if (t == s && !ha[t]) begin
              ++expp[i][t];
              break;
            end
            if (t == s + k) begin
              if (hb[t]) ++expf[i][t];
              else ++expp[i][t];
            end
          end
        end
      end
      for (int i = 0; i < 3; ++i) begin
        for (int t = 0; t < END - 2; ++t) begin
          `checkd(gotf[i][t], expf[i][t]);
          `checkd(gotp[i][t], expp[i][t]);
          total += expf[i][t];
          passes += expp[i][t];
          if (expf[i][t] > 1) ++together;
        end
      end
      for (int t = 0; t < END - 2; ++t) `checkd(gotf[5][t], expf[5][t]);
      for (int i = 3; i < 5; ++i) begin
        automatic int got = 0, exp = 0;
        for (int t = 0; t < END - 2; ++t) begin
          if (gotf[i][t] > expf[i][t]) `stop;
          got += gotf[i][t];
          exp += expf[i][t];
        end
        `checkd(exp, i == 3 ? 76 : 70);
        `checkd(got, i == 3 ? 63 : 47);
      end
      // Failures, ticks with failures of several attempts, and passes
      `checkd(total, 240);
      `checkd(together, 44);
      `checkd(passes, 110);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
