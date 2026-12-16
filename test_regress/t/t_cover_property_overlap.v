// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A cover property runs its pass statement once for each successful attempt,
// also for overlapping attempts succeeding on the same tick (IEEE 1800-2023
// 16.14.3), checked against a reference model.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  localparam int CYCLES = 1000;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire run = cyc >= 2 && cyc < CYCLES;
  wire a = run && (crc[4] | crc[5]);
  wire b = run && crc[8] && crc[9];
  wire c = run && (crc[12] | crc[13]);
  wire d = run && cyc[3:0] == 0;
  wire r = run && crc[20] && crc[21];

  bit ah[CYCLES + 8], bh[CYCLES + 8], ch[CYCLES + 8], dh[CYCLES + 8], rh[CYCLES + 8];
  always @(posedge clk) begin
    ah[cyc] = a;
    bh[cyc] = b;
    ch[cyc] = c;
    dh[cyc] = d;
    rh[cyc] = r;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int cov_range = 0;
  cover property (@(posedge clk) a ##[1:3] b) cov_range++;
  int cov_prefix = 0;
  cover property (@(posedge clk) a ##1 c ##[0:2] b) cov_prefix++;
  // Threads of a goto repetition have no fixed offset; attempts never complete together
  int cov_goto = 0;
  cover property (@(posedge clk) d ##1 c [-> 2]) cov_goto++;
  // The abort is in the final condition, but not in the range's clear condition
  int cov_abort = 0;
  cover property (@(posedge clk) sync_reject_on (r) d ##[1:3] b) cov_abort++;

  // A path through an AND combiner has no fixed offset: one attempt, ending at 4 and 5 and
  // matching both on 6, covers once
  wire s3 = cyc == 3, s4 = cyc == 4, s5 = cyc == 5, s6 = cyc == 6;
  int cov_and = 0;
  cover property (@(posedge clk) ((s3 and (s3 ##1 s4)) or (s3 ##2 s5)) ##[1:3] s6) cov_and++;

  // A leading repetition of several lengths: attempts of different starts complete together
  int cov_rep = 0;
  cover property (@(posedge clk) c [* 1:2] ##1 b) cov_rep++;
  // Reading a sequence's triggered state, set on the tick it ends
  sequence q;
    @(posedge clk) b;
  endsequence
  int cov_trig = 0;
  cover property (@(posedge clk) a ##[1:2] q.triggered) cov_trig++;
  // Sequences of several lengths at and past the bounds of the work and the latency of
  // attempts counted apart, each attempt covering once
  int cov_work = 0, cov_long = 0, cov_lat = 0, cov_late = 0;
  cover property (@(posedge clk) c [* 1:2] ##[1:15] b) cov_work++;
  cover property (@(posedge clk) c [* 1:2] ##[1:16] b) cov_long++;
  cover property (@(posedge clk) a ##[1:63] b) cov_lat++;
  cover property (@(posedge clk) a ##[1:64] b) cov_late++;
  // A sequence of one length, and an implication, whose attempts are not counted apart
  int cov_fixed = 0, cov_within = 0, cov_impl = 0;
  cover property (@(posedge clk) a ##2 b) cov_fixed++;
  cover property (@(posedge clk) a within (b ##2 c)) cov_within++;
  cover property (@(posedge clk) a |-> c ##[1:2] b) cov_impl++;
  // True if b holds in any cycle from s to e
  function automatic bit bAny(int s, int e);
    for (int k = s; k <= e; k++) if (bh[k]) return 1;
    return 0;
  endfunction

  function automatic int refRange();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(ah[s] && bAny(s + 1, s + 3));
    return n;
  endfunction
  function automatic int refPrefix();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(ah[s] && ch[s+1] && bAny(s + 1, s + 3));
    return n;
  endfunction

  function automatic int refGoto();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) begin
      automatic int seen = 0;
      if (dh[s]) for (int k = s + 1; k < CYCLES + 8 && seen < 2; k++) seen += int'(ch[k]);
      n += int'(seen == 2);
    end
    return n;
  endfunction

  function automatic int refAbort();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) begin
      automatic bit ok = 0;
      if (dh[s])
        for (int k = 0; k <= 3 && !rh[s+k]; k++)
          if (k > 0 && bh[s+k]) begin
            ok = 1;
            break;
          end
      n += int'(ok);
    end
    return n;
  endfunction

  // An attempt covers once, at its first match
  function automatic int refRep();
    int n = 0;
    for (int s = 0; s < CYCLES; s++)
      n += int'(ch[s] && (bh[s+1] || (ch[s+1] && bh[s+2])));
    return n;
  endfunction
  function automatic int refTrig();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(ah[s] && bAny(s + 1, s + 2));
    return n;
  endfunction
  function automatic int refRepRange(int last);
    int n = 0;
    for (int s = 0; s < CYCLES; s++)
      n += int'(ch[s] && (bAny(s + 1, s + last) || (ch[s+1] && bAny(s + 2, s + last + 1))));
    return n;
  endfunction
  function automatic int refRange2(int last);
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(ah[s] && bAny(s + 1, s + last));
    return n;
  endfunction
  function automatic int refWithin();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(bh[s] && ch[s+2] && (ah[s] || ah[s+1] || ah[s+2]));
    return n;
  endfunction
  function automatic int refFixed();
    int n = 0;
    for (int s = 0; s < CYCLES; s++) n += int'(ah[s] && bh[s+2]);
    return n;
  endfunction
  always @(negedge clk) begin
    if (cyc == CYCLES + 8) begin
      `checkd(cov_range, refRange());
      `checkd(cov_prefix, refPrefix());
      `checkd(cov_goto, refGoto());
      `checkd(cov_abort, refAbort());
      `checkd(cov_and, 1);
      `checkd(cov_rep, refRep());
      `checkd(cov_trig, refTrig());
      `checkd(cov_work, refRepRange(15));
      // Attempts of different starts matching on one tick may cover once
      `checkd(cov_long > 0, 1'b1);
      `checkd(cov_long <= refRepRange(16), 1'b1);
      `checkd(cov_lat, refRange2(63));
      `checkd(cov_late, refRange2(64));
      `checkd(cov_fixed, refFixed());
      `checkd(cov_within, refWithin());
      `checkd(cov_impl > 0, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
