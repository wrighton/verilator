// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication fails once for each attempt in which the consequent of some match of the
// antecedent fails (IEEE 1800-2023 16.12.7), and a negated consequent fails on the first match
// of its operand, and succeeds where the operand has no match (16.12.3). After an antecedent of
// several matches an attempt fails once, on the earliest failure of a consequent, and passes
// once all its consequents passed and its antecedent is decided; after an antecedent of one
// match, the negated consequent of an attempt waits for its operand apart from those of others.
// Each tick's failures, and passes, are checked against a model of each attempt.

module t (
    input clk
);
  localparam int END = 120;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire b = crc[13] & crc[19];
  wire c = crc[13] | crc[14] | crc[15];
  wire d = crc[20] ^ crc[21];
  wire e = crc[30] | crc[33];
  wire f = crc[40] | crc[41];
  bit hb[END + 8], hc[END + 8], hd[END + 8], he[END + 8], hf[END + 8];

  int gotf[6][END + 8], expf[6][END + 8], gotp[END + 8], expp[END + 8];
  int gotv[END + 8], expv[END + 8];
  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) b [-> 1:2] |-> not d)
    ++gotp[$sampled(cyc)]; else ++gotf[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) b [-> 1:2] |-> not (d ##1 e))
    else ++gotf[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) f ##[1:$] c |-> not (d ##1 e))
    else ++gotf[2][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) d [-> 1:3] |=> not e)
    else ++gotf[3][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) c ##[1:2] b |-> not (f ##1 d))
    else ++gotf[4][$sampled(cyc)];
  // With a pass action, run also for vacuous successes (16.14.1)
  assert property (@(posedge clk) disable iff (cyc > END) c ##2 e |=> not (f [-> 1]))
    ++gotv[$sampled(cyc)]; else ++gotf[5][$sampled(cyc)];
  // verilog_format: on

  // The tick the consequent 'not (x ##1 y)' started on t fails, or 0 if it passes
  function automatic int notSeqFail(int t, bit hx[END + 8], bit hy[END + 8]);
    return hx[t] && hy[t + 1] ? t + 1 : 0;
  endfunction

  always @(posedge clk) begin
    if (cyc < END + 8) begin
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 6) begin
      automatic int total = 0, together = 0, passes = 0;
      for (int s = 0; s <= END; ++s) begin
        automatic int k = 0, fail[5] = '{0, 0, 0, 0, 0}, last = 0;
        // b [-> 1:2]: matches on the first and the second b from s
        for (int t = s; t <= END && k < 2; ++t) begin
          if (!hb[t]) continue;
          ++k;
          last = t;
          if (fail[0] == 0 && hd[t]) fail[0] = t;
          if (fail[1] == 0 && notSeqFail(t, hd, he) != 0) fail[1] = t + 1;
        end
        if (fail[0] != 0) ++expf[0][fail[0]];
        else if (k == 2) ++expp[last];
        if (fail[1] != 0 && fail[1] <= END) ++expf[1][fail[1]];
        // f ##[1:$] c: a match on each c after the f of s
        if (hf[s]) begin
          for (int t = s + 1; t + 1 <= END; ++t) begin
            if (hc[t] && notSeqFail(t, hd, he) != 0) begin
              ++expf[2][t + 1];
              break;
            end
          end
        end
        // d [-> 1:3] |=> not e: the consequents on the tick after each of three d
        k = 0;
        for (int t = s; t + 1 <= END && k < 3; ++t) begin
          if (!hd[t]) continue;
          ++k;
          if (he[t + 1]) begin
            ++expf[3][t + 1];
            break;
          end
        end
        // c ##2 e |=> not (f [-> 1]): passes vacuously where the antecedent fails, and fails on
        // the first f from s + 3
        if (!hc[s]) ++expv[s];
        else if (!he[s + 2]) begin
          if (s + 2 <= END) ++expv[s + 2];
        end else begin
          for (int t = s + 3; t <= END; ++t) begin
            if (hf[t]) begin
              ++expf[5][t];
              break;
            end
          end
        end
        // c ##[1:2] b: matches on s + 1 and s + 2
        if (hc[s]) begin
          for (int t = s + 1; t <= s + 2 && t + 1 <= END; ++t) begin
            if (hb[t] && notSeqFail(t, hf, hd) != 0) begin
              ++expf[4][t + 1];
              break;
            end
          end
        end
      end
      for (int i = 0; i < 6; ++i) begin
        for (int t = 0; t <= END; ++t) begin
          `checkd(gotf[i][t], expf[i][t]);
          total += expf[i][t];
          if (expf[i][t] > 1) ++together;
        end
      end
      for (int t = 0; t <= END; ++t) begin
        `checkd(gotp[t], expp[t]);
        `checkd(gotv[t], expv[t]);
        passes += expp[t] + expv[t];
      end
      // Failures, ticks with failures of several attempts, and passes, so each check above is
      // exercised
      `checkd(total, 423);
      `checkd(together, 87);
      `checkd(passes, 76);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
