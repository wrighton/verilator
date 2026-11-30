// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Implications of an antecedent of several matches into an until or an s_eventually,
// against a model of each attempt: an attempt fails once, on the first tick a consequent of
// one of its matches fails, and passes once, when no more matches can come and each
// consequent matched (IEEE 1800-2023 16.12.7, 16.12.12, 16.12.13). A disable iff cancels the
// attempts started before it (16.12.1). A strong consequent pending at the end of simulation
// fails its attempt there, which each line "EOS" of the output is, after the expected count.

module t;
  localparam int CYCLES = 90;
  // An attempt ends with a PASS or a FAIL, or is left with a consequent PENDING, or WAITING
  // for more matches of its antecedent
  localparam int PENDING = 0, PASS = 1, FAIL = 2, WAITING = 3;
  localparam int ROWS = 8;

  logic clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  bit in_final = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[1];
  wire b = crc[2] & crc[3];
  wire c = crc[4] | crc[5];
  wire d = crc[6];
  // None near the end, so consequents waiting for it are pending there
  wire e = crc[7] & crc[8] & crc[9] && cyc < CYCLES - 12;
  wire rst = crc[10] & crc[11] & crc[12] & crc[13];

  int fails[ROWS][CYCLES + 1], passes[ROWS][CYCLES + 1];
  int covers = 0, gotoCovers = 0, strongCovers = 0;
  assert property (@(posedge clk) b [-> 1:2] |-> c until e) passes[0][$sampled(cyc)]++;
  else fails[0][$sampled(cyc)]++;
  assert property (@(posedge clk) d ##[1:2] b |-> c until_with e) passes[1][$sampled(cyc)]++;
  else fails[1][$sampled(cyc)]++;
  assert property (@(posedge clk) b [-> 1] |-> s_eventually e) passes[2][$sampled(cyc)]++;
  else if (in_final) $display("EOS b [-> 1] |-> s_eventually e");
  else fails[2][$sampled(cyc)]++;
  assert property (@(posedge clk) d ##[1:2] b |=> c s_until e) passes[3][$sampled(cyc)]++;
  else if (in_final) $display("EOS d ##[1:2] b |=> c s_until e");
  else fails[3][$sampled(cyc)]++;
  assert property (@(posedge clk) disable iff (rst) b [-> 1:2] |-> c s_until_with e)
    passes[4][$sampled(cyc)]++;
  else if (in_final) $display("EOS disable iff (rst) b [-> 1:2] |-> c s_until_with e");
  else fails[4][$sampled(cyc)]++;
  assert property (@(posedge clk) (a ##1 b) or (c ##2 d) |-> s_eventually e)
    passes[5][$sampled(cyc)]++;
  else if (in_final) $display("EOS (a ##1 b) or (c ##2 d) |-> s_eventually e");
  else fails[5][$sampled(cyc)]++;
  // A consequent of several threads, waiting in a goto repetition range, after an antecedent of
  // one match
  assert property (@(posedge clk) a ##2 d |=> b [-> 1:2]) passes[6][$sampled(cyc)]++;
  else fails[6][$sampled(cyc)]++;
  assert property (@(posedge clk) a ##2 d |-> b [-> 2:3]) passes[7][$sampled(cyc)]++;
  else fails[7][$sampled(cyc)]++;
  cover property (@(posedge clk) b [-> 1:2] |-> c until e) covers++;
  cover property (@(posedge clk) a ##2 d |=> b [-> 1:2]) gotoCovers++;
  // A cover of a strong consequent: no end-of-simulation failure
  cover property (@(posedge clk) d ##[1:2] b |=> c s_until e) strongCovers++;

  final in_final = 1;

  bit ha[CYCLES], hb[CYCLES], hc[CYCLES], hd[CYCLES], he[CYCLES], hrst[CYCLES];

  // The consequent of row r started on tick m, ending its attempt with PASS or FAIL on tick
  // endr, or PENDING after the last tick
  function automatic int consequent(int r, int m, output int endr);
    int nb = 0;  // The b of a goto repetition seen
    for (int t = m; t < CYCLES; ++t) begin
      endr = t;
      if (r == 1 || r == 4) begin  // c until_with e
        if (!hc[t]) return FAIL;
        if (he[t]) return PASS;
      end else if (r == 2 || r == 5) begin  // s_eventually e
        if (he[t]) return PASS;
      end else if (r == 6) begin  // b [-> 1:2], first matching on the first b
        if (hb[t]) return PASS;
      end else if (r == 7) begin  // b [-> 2:3], first matching on the second b
        if (hb[t] && ++nb == 2) return PASS;
      end else begin  // c until e
        if (he[t]) return PASS;
        if (!hc[t]) return FAIL;
      end
    end
    return PENDING;
  endfunction

  // Attempt s of row r: its result, the tick it has it on, and whether the antecedent matched
  function automatic int attempt(int r, int s, output int endr, output bit matchedr);
    int matchEnds[$];
    int last;  // Last tick an antecedent match may end on, CYCLES if after the last tick
    int failEnd = -1;
    bit pending = 0;
    if (r == 0 || r == 2 || r == 4) begin  // b [-> 1:2], b [-> 1]
      last = CYCLES;
      for (int t = s; t < CYCLES; ++t) begin
        if (!hb[t]) continue;
        matchEnds.push_back(t);
        if (r == 2 || matchEnds.size() == 2) begin
          last = t;
          break;
        end
      end
    end else if (r == 6 || r == 7) begin  // a ##2 d
      last = ha[s] ? s + 2 : s;
      if (ha[s] && s + 2 < CYCLES && hd[s + 2]) matchEnds.push_back(s + 2);
    end else if (r == 1 || r == 3) begin  // d ##[1:2] b
      last = hd[s] ? s + 2 : s;
      if (hd[s] && s + 1 < CYCLES && hb[s + 1]) matchEnds.push_back(s + 1);
      if (hd[s] && s + 2 < CYCLES && hb[s + 2]) matchEnds.push_back(s + 2);
    end else begin  // (a ##1 b) or (c ##2 d)
      last = hc[s] ? s + 2 : ha[s] ? s + 1 : s;
      if (ha[s] && s + 1 < CYCLES && hb[s + 1]) matchEnds.push_back(s + 1);
      if (hc[s] && s + 2 < CYCLES && hd[s + 2]) matchEnds.push_back(s + 2);
    end
    matchedr = matchEnds.size() > 0;
    endr = last;
    foreach (matchEnds[i]) begin
      int cend;
      int cres;
      cres = consequent(r, r == 3 || r == 6 ? matchEnds[i] + 1 : matchEnds[i], cend);
      if (cres == FAIL && (failEnd < 0 || cend < failEnd)) failEnd = cend;
      if (cres == PENDING) pending = 1;
      if (cres == PASS && cend > endr) endr = cend;
    end
    if (failEnd >= 0) begin
      endr = failEnd;
      return FAIL;
    end
    if (pending) return PENDING;
    return last >= CYCLES ? WAITING : PASS;
  endfunction

  always @(posedge clk) begin
    ha[cyc] = a;
    hb[cyc] = b;
    hc[cyc] = c;
    hd[cyc] = d;
    he[cyc] = e;
    hrst[cyc] = rst;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES - 1) begin
      int expFails[ROWS][CYCLES];
      int expPasses[ROWS][CYCLES];
      int eos[ROWS];
      int expCovers;
      int expGotoCovers;
      int expStrongCovers;
      int nfails[ROWS];
      int npasses[ROWS];
      for (int r = 0; r < ROWS; ++r) begin
        for (int s = 0; s < CYCLES; ++s) begin
          int endt;
          int res;
          bit matched;
          bit cancelled;
          if (r == 4 && hrst[s]) continue;
          res = attempt(r, s, endt, matched);
          cancelled = 0;
          if (r == 4) begin
            for (int t = s + 1; t <= (res == PASS || res == FAIL ? endt : CYCLES - 1); ++t) begin
              if (hrst[t]) cancelled = 1;
            end
          end
          if (cancelled) continue;
          if (res == FAIL) ++expFails[r][endt];
          if (res == PASS) ++expPasses[r][endt];
          // Rows 2 to 5 are strong
          if (res == PENDING && r >= 2 && r <= 5) ++eos[r];
          // A cover counts the attempts passing nonvacuously, and runs its pass statement on
          // each passing, vacuously too (IEEE 1800-2023 16.14.3), on the ticks before this one
          if (r == 0 && res == PASS && endt < CYCLES - 1) ++expCovers;
          if (r == 6 && res == PASS && endt < CYCLES - 1) ++expGotoCovers;
          if (r == 3 && res == PASS && endt < CYCLES - 1) ++expStrongCovers;
        end
      end
      // Ticks before this one; its own attempts report after this check
      for (int r = 0; r < ROWS; ++r) begin
        for (int t = 0; t < CYCLES - 1; ++t) begin
          `checkd(fails[r][t], expFails[r][t]);
          `checkd(passes[r][t], expPasses[r][t]);
          nfails[r] += expFails[r][t];
          npasses[r] += expPasses[r][t];
        end
        // Each row passes, and each but of an s_eventually or a goto repetition also fails
        // before the end
        `checkd(nfails[r] > 0, r != 2 && r != 5 && r != 6 && r != 7);
        `checkd(npasses[r] > 0, 1'b1);
      end
      `checkd(covers, expCovers);
      `checkd(gotoCovers, expGotoCovers);
      `checkd(strongCovers, expStrongCovers);
      for (int r = 2; r <= 5; ++r) $display("EXPECT %0d EOS of row %0d", eos[r], r);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
