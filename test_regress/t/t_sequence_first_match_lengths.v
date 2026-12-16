// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// first_match(seq) matches on the first tick a match of seq from its start ends
// (IEEE 1800-2023 16.9.8), also when a later element follows it or it is an antecedent
module t (
    input clk
);
  localparam int CYCLES = 200;
  localparam int ROWS = 21;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] && crc[1];
  // Overlapping attempts, several waiting for one tick
  wire p = crc[0];
  wire b = crc[4];
  wire c = crc[8] || crc[9];
  wire d = crc[12];
  wire e = crc[16];

  bit ha[CYCLES], hp[CYCLES], hb[CYCLES], hc[CYCLES], hd[CYCLES], he[CYCLES];
  int fails[ROWS][CYCLES];
  int nfails[ROWS];

  // A wait for the first tick of a condition, then a check on that tick
  assert property (@(posedge clk) p |-> first_match(##[0:$] (b && c)) ##0 (d === e))
  else fails[0][$sampled(cyc)]++;
  assert property (@(posedge clk) first_match(##[0:$] (b && c)) ##0 (d === e))
  else fails[1][$sampled(cyc)]++;
  assert property (@(posedge clk) p |-> first_match(##[1:$] b) ##0 c)
  else fails[2][$sampled(cyc)]++;
  assert property (@(posedge clk) first_match(##[1:$] b) ##0 c)
  else fails[3][$sampled(cyc)]++;
  // Repetitions
  assert property (@(posedge clk) a |-> first_match(c [* 1:3]) ##1 d)
  else fails[4][$sampled(cyc)]++;
  assert property (@(posedge clk) p |-> first_match(b [= 2:3]) ##1 c)
  else fails[5][$sampled(cyc)]++;
  assert property (@(posedge clk) p |-> first_match(b [-> 1:2]) ##1 c)
  else fails[6][$sampled(cyc)]++;
  // A fixed prefix before an unbounded delay
  assert property (@(posedge clk) a |-> first_match(b ##[2:$] c) ##1 e)
  else fails[7][$sampled(cyc)]++;
  // At the end of a property, the first match decides as any other
  assert property (@(posedge clk) a |-> b ##1 first_match(c [* 1:3]))
  else fails[8][$sampled(cyc)]++;
  // An antecedent, whose first match only starts the consequent
  assert property (@(posedge clk) first_match(a ##[1:3] b) |-> c)
  else fails[9][$sampled(cyc)]++;
  // A cover sequence, matching once for each start
  cover sequence (@(posedge clk) first_match(a ##[1:3] b)) fails[10][$sampled(cyc)]++;
  // An operand of a property operator, a property decided by its first match
  assert property (@(posedge clk) a |-> sync_accept_on (e) first_match(c [* 1:3]))
  else fails[11][$sampled(cyc)]++;
  // A first match after a prefix, followed by another element
  assert property (@(posedge clk) a |-> (b ##1 first_match(c [* 1:3])) ##1 d)
  else fails[12][$sampled(cyc)]++;
  // first_match of a first_match is one first_match
  assert property (@(posedge clk) a |-> first_match(first_match(c [* 1:3])) ##1 d)
  else fails[13][$sampled(cyc)]++;
  // Only the first match of an operand of an intersect can match the other operand
  assert property (@(posedge clk) a |-> first_match(c [* 1:3]) intersect (d [* 1:2]))
  else if ($sampled(cyc) < CYCLES - 1) nfails[14]++;
  // A cover sequence of a first match after a prefix of one length, matching once for each start
  cover sequence (@(posedge clk) first_match(a ##1 c [* 1:3])) fails[15][$sampled(cyc)]++;
  // And an antecedent of one
  assert property (@(posedge clk) first_match(a ##1 c [* 1:3]) |-> d)
  else fails[16][$sampled(cyc)]++;
  // Down a chain, ##1 being left-associative
  cover sequence (@(posedge clk) first_match(a ##1 b ##1 c [* 1:3])) fails[17][$sampled(cyc)]++;
  // Of a goto and a nonconsecutive repetition, and without a prefix
  assert property (@(posedge clk) first_match(a ##1 b [-> 1:2]) |-> d)
  else fails[18][$sampled(cyc)]++;
  assert property (@(posedge clk) first_match(a ##1 b [= 1:2]) |-> d)
  else fails[19][$sampled(cyc)]++;
  cover sequence (@(posedge clk) first_match(##2 c [* 1:3])) fails[20][$sampled(cyc)]++;

  // The first tick from 'from' on with x, or -1
  function automatic int first(ref bit x[CYCLES], input int from, input int last = CYCLES - 1);
    for (int i = from; i <= last && i < CYCLES; ++i) if (x[i]) return i;
    return -1;
  endfunction
  // The n-th tick from 'from' on with x, or -1
  function automatic int nth(ref bit x[CYCLES], input int from, input int n);
    for (int i = from; i < CYCLES; ++i) if (x[i] && --n == 0) return i;
    return -1;
  endfunction
  // Count a failure at 'at' if it is in the checked window and 'ok' is false
  function automatic void fail(ref int exp[CYCLES], input int at, input bit ok);
    if (at >= 0 && at < CYCLES - 1 && !ok) ++exp[at];
  endfunction

  always @(posedge clk) begin
    ha[cyc] = a;
    hp[cyc] = p;
    hb[cyc] = b;
    hc[cyc] = c;
    hd[cyc] = d;
    he[cyc] = e;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES - 1) begin
      int exp[ROWS][CYCLES];
      bit hbc[CYCLES];
      int nexp[ROWS];
      int t;
      for (int s = 0; s < CYCLES; ++s) hbc[s] = hb[s] && hc[s];
      for (int s = 0; s < CYCLES; ++s) begin
        if (s < CYCLES - 3 && hc[s+2]) ++exp[20][s+2];
        t = first(hbc, s);
        if (hp[s] && t >= 0) fail(exp[0], t, hd[t] === he[t]);
        if (t >= 0) fail(exp[1], t, hd[t] === he[t]);
        t = first(hb, s + 1);
        if (hp[s] && t >= 0) fail(exp[2], t, hc[t]);
        if (t >= 0) fail(exp[3], t, hc[t]);
        if (hp[s]) begin
          t = nth(hb, s, 2);
          if (t >= 0) fail(exp[5], t + 1, hc[t+1]);
          t = first(hb, s);
          if (t >= 0) fail(exp[6], t + 1, hc[t+1]);
        end
        if (ha[s]) begin
          if (!hc[s]) fail(exp[4], s, 0);
          else fail(exp[4], s + 1, hd[s+1]);
          if (!hc[s]) fail(exp[13], s, 0);
          else fail(exp[13], s + 1, hd[s+1]);
          if (!hb[s]) fail(exp[7], s, 0);
          else begin
            t = first(hc, s + 2);
            if (t >= 0) fail(exp[7], t + 1, he[t+1]);
          end
          if (!hb[s]) fail(exp[8], s, 0);
          else fail(exp[8], s + 1, hc[s+1]);
          fail(exp[11], s, hc[s] || he[s]);
          if (!hb[s]) fail(exp[12], s, 0);
          else if (!hc[s+1]) fail(exp[12], s + 1, 0);
          else fail(exp[12], s + 2, hd[s+2]);
          t = first(hb, s + 1, s + 3);
          // Each attempt fails, also when the matches of others end on its tick
          if (t >= 0 && t < CYCLES - 1 && !hc[t]) ++exp[9][t];
          if (t >= 0 && t < CYCLES - 1) ++exp[10][t];
          if (s < CYCLES - 2 && !(hc[s] && hd[s])) ++nexp[14];
          if (s < CYCLES - 2 && hc[s+1]) ++exp[15][s+1];
          if (s < CYCLES - 2 && hc[s+1]) fail(exp[16], s + 1, hd[s+1]);
          if (s < CYCLES - 3 && hb[s+1] && hc[s+2]) ++exp[17][s+2];
          t = first(hb, s + 1);
          if (t >= 0) fail(exp[18], t, hd[t]);
          if (t >= 0) fail(exp[19], t, hd[t]);
        end
      end
      for (int r = 0; r < ROWS; ++r) begin
        if (r == 14) continue;
        for (int i = 0; i < CYCLES - 1; ++i) begin
          if (r == 10) begin
            // Matches of different starts ending on one tick may count once
            `checkd(fails[r][i] > 0, exp[r][i] > 0);
            `checkd(fails[r][i] <= exp[r][i], 1'b1);
          end else begin
            if (fails[r][i] !== exp[r][i]) $write("row %0d tick %0d\n", r, i);
            `checkd(fails[r][i], exp[r][i]);
          end
          nexp[r] += exp[r][i];
        end
      end
      `checkd(nfails[14], nexp[14]);
      // Each row fails or matches, so each check above is exercised
      for (int r = 0; r < ROWS; ++r) `checkd(nexp[r] > 0, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
