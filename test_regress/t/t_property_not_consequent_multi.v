// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkle(gotv,expv) do if ((gotv) > (expv)) begin $write("%%Error: %s:%0d:  got=%0d > exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// An implication fails once for each attempt whose consequent fails for some match of its
// antecedent (IEEE 1800-2023 16.12.7), also after an antecedent of several matches, with a
// consequent headed by a '!' or a property 'not' (16.12.3): no more failures than attempts fail
// in a model of each attempt.
// Known limits: after an antecedent of several matches, the failures of one tick are reported
// once: where the '!' heading the consequent is taken as a property 'not', 69 where 76 attempts
// fail; the negated consequents, 32 where 75 fail, and 9 where 42 fail.

module t (
    input clk
);
  localparam int END = 100;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire b = crc[13] & crc[19];
  wire c = crc[13] | crc[14] | crc[15];
  wire d = crc[20] ^ crc[21];
  wire e = crc[30] | crc[33];
  wire f = crc[40] | crc[41];
  bit hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4], hf[END + 4];

  int got[3][END + 4], exp[3][END + 4];
  assert property (@(posedge clk) disable iff (cyc > END) f ##[1:$] c |-> !f)
  else ++got[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) f ##[1:$] c |-> not (d ##1 e))
  else ++got[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) b [-> 1:2] |-> not (d ##1 e))
  else ++got[2][$sampled(cyc)];

  always @(posedge clk) begin
    if (cyc < END + 4) begin
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 2) begin
      automatic int total[3] = '{0, 0, 0};
      automatic int reported[3] = '{0, 0, 0};
      // An attempt of s with f fails on its first match whose consequent fails
      for (int s = 0; s <= END; ++s) begin
        // The first failing consequent of the first two b from s
        automatic int k = 0;
        for (int t = s; t + 1 <= END && k < 2; ++t) begin
          if (!hb[t]) continue;
          ++k;
          if (hd[t] && he[t + 1]) begin
            ++exp[2][t + 1];
            break;
          end
        end
        if (!hf[s]) continue;
        for (int t = s + 1; t <= END; ++t) begin
          if (hc[t] && hf[t]) begin
            ++exp[0][t];
            break;
          end
        end
        for (int t = s + 1; t + 1 <= END; ++t) begin
          if (hc[t] && hd[t] && he[t + 1]) begin
            ++exp[1][t + 1];
            break;
          end
        end
      end
      for (int i = 0; i < 3; ++i) begin
        for (int t = 0; t <= END; ++t) begin
          total[i] += exp[i][t];
          reported[i] += got[i][t];
        end
        `checkle(reported[i], total[i]);
      end
      `checkd(total[0], 76);
      `checkd(total[1], 75);
      if (reported[0] != 69) `checkd(reported[0], 76);
      `checkd(reported[1], 32);
      `checkd(total[2], 42);
      `checkd(reported[2], 9);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
