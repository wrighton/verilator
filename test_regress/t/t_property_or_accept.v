// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property 'or' of a boolean and an accept_on: an attempt fails when both operands fail (IEEE
// 1800-2023 16.12.4), and the acceptance of the accept_on is a success of its operand (16.12.14).
// Each tick's failures are checked against a model of each attempt, also under 'not not', which
// is its operand (16.12.3). With a pass action, or negated, it is unsupported, see
// t_property_or_accept_unsup.
module t (
    input clk
);
  localparam int END = 120;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[1] & crc[2];
  wire b = crc[9] | crc[11];
  wire c = crc[13] | crc[14];
  wire d = crc[20] & crc[23];
  wire e = crc[29] & crc[33];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4];

  int gotf[5][END + 4], expf[5][END + 4];
  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) a or (accept_on (e) (c ##1 b)))
    else ++gotf[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) a or (sync_accept_on (e) (c ##1 b)))
    else ++gotf[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) (accept_on (e) (c ##2 b)) or a)
    else ++gotf[2][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) a or (accept_on (e) (reject_on (d) (c ##1 b))))
    else ++gotf[3][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) not not (a or (accept_on (e) (c ##1 b))))
    else ++gotf[4][$sampled(cyc)];
  // verilog_format: on

  always @(posedge clk) begin
    if (cyc < END + 4) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 2) begin
      automatic int total = 0, together = 0;
      for (int s = 0; s < END - 2; ++s) begin
        // An attempt of s passes on s if a or e holds (accepted before c ##k b fails), fails on
        // s if c does not hold, and else is decided on the tick of b or of the acceptance; with
        // the reject_on, it fails on the first tick d holds before then
        for (int i = 0; i < 5; ++i) begin
          automatic int k = i == 2 ? 2 : 1;
          if (ha[s] || he[s]) continue;
          // reject_on (d) rejects the attempt on the first tick d holds before it ends
          if (i == 3 && hd[s]) begin
            ++expf[i][s];
            continue;
          end
          if (!hc[s]) begin
            ++expf[i][s];
            continue;
          end
          for (int t = s + 1; t <= s + k; ++t) begin
            if (he[t]) break;
            if (i == 3 && hd[t]) begin
              ++expf[i][t];
              break;
            end
            if (t == s + k && !hb[t]) ++expf[i][t];
          end
        end
      end
      for (int i = 0; i < 5; ++i) begin
        for (int t = 0; t < END - 2; ++t) begin
          `checkd(gotf[i][t], expf[i][t]);
          total += expf[i][t];
          if (expf[i][t] > 1) ++together;
        end
      end
      // Failures, and ticks with failures of several attempts, so each check above is exercised
      `checkd(total, 158);
      `checkd(together, 22);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
