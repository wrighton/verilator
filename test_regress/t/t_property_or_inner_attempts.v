// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A sequence 'or' with a multi-cycle operand, of no length bound or of a bound one, inside another
// operator: an attempt passes on its first match, and fails once every operand has failed (IEEE
// 1800-2023 16.9.7, 16.12.7, 16.14.3). Each tick's failures of the assertions and pass
// statements of the covers, of their vacuous successes too, are checked against a model of each
// attempt.
module t (
    input clk
);
  localparam int END = 90;
  localparam int NEVER = 1 << 20;
  localparam int ROWS = 9;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17] | crc[19];
  wire d = crc[21] & crc[25];
  wire e = crc[29] | crc[33];
  wire f = crc[37] & crc[41];
  bit ha[END + 8], hb[END + 8], hc[END + 8], hd[END + 8], he[END + 8], hf[END + 8];
  int got[ROWS][END + 1];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> ##1 b ##0 ((c [*1:$]) or (!d)) ##1 (e || f))
  else ++got[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> b ##1 ((c [*2:$]) or (!d)) ##0 (e || f))
  else ++got[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> ##1 b ##0 ((!d) or (c [*1:$])) ##1 e)
  else ++got[2][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> b ##0 ((c [*1:$]) or (##[2:$] d)) ##1 (e || f))
  else ++got[3][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END)
                  a ##1 b ##0 ((c [*1:$]) or (!d)) ##1 (e || f))
    ++got[4][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END)
                  a |-> ##1 b ##0 ((c [*1:$]) or (!d)) ##1 (e || f))
    ++got[5][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |-> b ##1 ((!d) or (c [*1:2])) ##1 (e || f))
  else ++got[6][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END)
                   a |=> ((b ##1 c) or (!d)) ##0 (e || f))
  else ++got[7][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) a ##0 ((c [*2]) or (b ##1 c)) ##1 e)
  else ++got[8][$sampled(cyc)];

  // An operand starting at t: c [*min:$] (kind 0), !d (kind 1), ##[min:$] d (kind 2), c [*1:2]
  // (kind 3), b ##1 c (kind 4) or c [*2] (kind 5). Sets
  // the ticks it matches on in hits, before the end of the trace, and the tick it dies on: -1
  // if it ends with its matches, NEVER if it may still match at the end of the trace.
  function automatic void operand(input int kind, input int min, input int t,
                                  ref bit hits[END + 8], ref int death);
    death = -1;
    if (kind == 0) begin
      death = NEVER;
      for (int u = t; u < END + 8; ++u) begin
        if (!hc[u]) begin
          death = u;
          break;
        end
        if (u - t + 1 >= min) hits[u] = 1;
      end
    end else if (kind == 1) begin
      if (!hd[t]) hits[t] = 1;
      else death = t;
    end else if (kind == 3) begin
      if (!hc[t]) death = t;
      else begin
        hits[t] = 1;
        if (hc[t+1]) hits[t+1] = 1;
      end
    end else if (kind == 4) begin
      if (!hb[t]) death = t;
      else if (!hc[t+1]) death = t + 1;
      else hits[t+1] = 1;
    end else if (kind == 5) begin
      if (!hc[t]) death = t;
      else if (!hc[t+1]) death = t + 1;
      else hits[t+1] = 1;
    end else begin
      death = NEVER;
      for (int u = t + min; u < END + 8; ++u) if (hd[u]) hits[u] = 1;
    end
  endfunction
  // The tick an attempt resolves on, from the start of the 'or' at t1, with operands of kinds
  // k1 and k2, then ##j2 and the tail (e || f, or e alone); passed set if it passes
  function automatic int resolve(input int t1, input int k1, input int min1, input int k2,
                                 input int min2, input int j2, input bit tailE,
                                 output bit passed);
    bit m[END + 8];
    int d1, d2, last, first;
    m = '{default: 0};
    operand(k1, min1, t1, m, d1);
    operand(k2, min2, t1, m, d2);
    first = NEVER;
    last = d1 > d2 ? d1 : d2;
    for (int u = t1; u + j2 < END + 8; ++u) begin
      if (m[u]) begin
        if (he[u+j2] || (!tailE && hf[u+j2])) begin
          if (u + j2 < first) first = u + j2;
        end else if (u + j2 > last && last != NEVER) begin
          last = u + j2;
        end
      end
    end
    passed = first != NEVER;
    return passed ? first : last;
  endfunction

  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 7) begin
      int exp[ROWS][END + 1];
      int total[ROWS];
      for (int s = 0; s <= END; ++s) begin
        int r;
        bit passed;
        if (!ha[s]) begin
          // The pass statement of the cover of row 5 runs on its vacuous success too
          ++exp[5][s];
          continue;
        end
        // Row 0, and the covers of rows 4 and 5, of the same sequence after a
        if (!hb[s+1]) begin
          if (s + 1 <= END) ++exp[0][s+1];
        end else begin
          r = resolve(s + 1, 0, 1, 1, 0, 1, 0, passed);
          if (r <= END) begin
            if (!passed) ++exp[0][r];
            else begin
              ++exp[4][r];
              ++exp[5][r];
            end
          end
        end
        // Row 1
        if (!hb[s]) ++exp[1][s];
        else begin
          r = resolve(s + 1, 0, 2, 1, 0, 0, 0, passed);
          if (r <= END && !passed) ++exp[1][r];
        end
        // Row 2
        if (!hb[s+1]) begin
          if (s + 1 <= END) ++exp[2][s+1];
        end else begin
          r = resolve(s + 1, 1, 0, 0, 1, 1, 1, passed);
          if (r <= END && !passed) ++exp[2][r];
        end
        // Row 3: the operand of no length bound never fails
        if (!hb[s]) ++exp[3][s];
        else begin
          r = resolve(s, 0, 1, 2, 2, 1, 0, passed);
          if (r <= END && !passed) ++exp[3][r];
        end
        // Row 6
        if (!hb[s]) ++exp[6][s];
        else begin
          r = resolve(s + 1, 1, 0, 3, 0, 1, 0, passed);
          if (r <= END && !passed) ++exp[6][r];
        end
        // Row 7
        r = resolve(s + 1, 4, 0, 1, 0, 0, 0, passed);
        if (r <= END && !passed) ++exp[7][r];
      end
      // Row 8, of the sequence, attempted on each tick
      for (int s = 0; s <= END; ++s) begin
        int r;
        bit passed;
        if (!ha[s]) ++exp[8][s];
        else begin
          r = resolve(s, 5, 0, 4, 0, 1, 1, passed);
          if (r <= END && !passed) ++exp[8][r];
        end
      end
      for (int i = 0; i < ROWS; ++i) begin
        total[i] = 0;
        for (int k = 0; k <= END; ++k) begin
          `checkd(got[i][k], exp[i][k]);
          total[i] += exp[i][k];
        end
      end
      // Each row has outcomes
      for (int i = 0; i < ROWS; ++i) if (total[i] == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
