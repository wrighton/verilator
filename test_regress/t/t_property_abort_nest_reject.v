// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// Failures of two reject_on over an accept_on, against a model of each attempt. The outer abort
// rejects an attempt also on its first tick (IEEE 1800-2023 16.12.14): on each tick from the
// start of the attempt the outer reject_on decides it first, then the inner one, then the
// accept_on, then the sequence.

module t (
    input clk
);
  localparam int END = 120;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[3] | crc[9];
  wire b = crc[13] | crc[19];
  wire d = crc[7] & crc[8];
  wire e = crc[21] & crc[2];
  wire f = crc[29] & crc[33];
  bit ha[END + 4], hb[END + 4], hd[END + 4], he[END + 4], hf[END + 4];

  int gotf[3][END + 4], expf[3][END + 4];
  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END)
                   sync_reject_on (f) (sync_reject_on (d) (sync_accept_on (e) (a ##1 b))))
    else ++gotf[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   sync_reject_on (f) (sync_reject_on (f) (sync_accept_on (e) (a ##1 b))))
    else ++gotf[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (sync_reject_on (f) (sync_reject_on (d) (b ##1 a))))
    else ++gotf[2][$sampled(cyc)];
  // verilog_format: on

  always @(posedge clk) begin
    if (cyc < END + 4) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 2) begin
      automatic int total = 0, first = 0;
      for (int s = 0; s < END - 2; ++s) begin
        for (int i = 0; i < 2; ++i) begin
          for (int t = s; t <= s + 1; ++t) begin
            if (hf[t] || (i == 0 ? hd[t] : hf[t])) begin
              ++expf[i][t];
              if (t == s) ++first;
              break;
            end
            if (he[t]) break;
            if (t == s && !ha[t]) begin
              ++expf[i][t];
              break;
            end
            if (t == s + 1 && !hb[t]) ++expf[i][t];
          end
        end
        // a or the nest of two reject_on, with no accept_on
        if (!ha[s]) begin
          for (int t = s; t <= s + 1; ++t) begin
            if (hf[t] || hd[t] || (t == s ? !hb[t] : !ha[t])) begin
              ++expf[2][t];
              break;
            end
          end
        end
      end
      for (int i = 0; i < 3; ++i) begin
        for (int t = 0; t < END - 2; ++t) begin
          `checkd(gotf[i][t], expf[i][t]);
          total += expf[i][t];
        end
      end
      // Failures, and those on the first tick of an attempt by the outer reject_on
      `checkd(total, 172);
      `checkd(first, 86);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
