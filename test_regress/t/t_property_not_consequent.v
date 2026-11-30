// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication with a negated until consequent fails where the until holds (IEEE 1800-2023
// 16.12.3), once for each attempt, also when several attempts fail on one tick: the failures
// of each row are checked tick by tick against the attempts of the until, and the asserted
// implication's passes too. A negated boolean consequent after an antecedent of two ticks
// passes once for each attempt, also vacuously (16.14.1).
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  localparam int END = 80;
  localparam int CYCLES = END + 20;
  localparam int ROWS = 8;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] || crc[1];
  wire b = crc[4] || crc[5] || crc[6];
  wire c = crc[8] && crc[9];

  bit ha[CYCLES], hb[CYCLES], hc[CYCLES];
  int passes[ROWS][CYCLES];
  int fails[ROWS][CYCLES];

`define ROW(r, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) passes[r][$sampled(cyc)]++; \
  else fails[r][$sampled(cyc)]++;

  `ROW(0, a |-> not (b until c))
  `ROW(1, a |=> not (b until c))
  `ROW(2, a |-> not (b until_with c))
  `ROW(3, a |-> (b until c))
  `ROW(4, a ##1 b |=> !c)
  `ROW(5, !a ##1 c |-> not (c))
  // After an antecedent of two matches, each starting an until whose holding fails the attempt
  `ROW(6, a [-> 1:2] |-> not (b until c))
  `ROW(7, a [-> 1:2] |-> not (s_eventually c))
  // A cover counts the attempts passing nonvacuously
  int covers = 0;
  int rowPasses;
  cover property (@(posedge clk) disable iff (cyc > END) a ##1 b |=> !c) covers++;

  // The tick an attempt from s of 'b until c' (withp: until_with) is decided, and whether it
  // holds; -1 if it is not decided by END
  function automatic int untilEnd(int s, bit withp, output bit holds);
    for (int t = s; t <= END; ++t) begin
      if (withp ? hb[t] && hc[t] : hc[t]) begin
        holds = 1;
        return t;
      end
      if (!hb[t]) begin
        holds = 0;
        return t;
      end
    end
    holds = 0;
    return -1;
  endfunction

  int expPasses[ROWS][CYCLES];
  int expCovers;
  int expFails[ROWS][CYCLES];
  always @(posedge clk) begin
    if (cyc < CYCLES) begin
      ha[cyc] <= a;
      hb[cyc] <= b;
      hc[cyc] <= c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES - 1) begin
      expPasses = '{default: '{default: 0}};
      expFails = '{default: '{default: 0}};
      for (int s = 0; s <= END; ++s) begin
        bit holds;
        int t;
        // Attempts of rows 4 and 5, deciding by END
        if (!ha[s]) ++expPasses[4][s];
        else if (s + 1 <= END && !hb[s + 1]) ++expPasses[4][s + 1];
        else if (s + 2 <= END && !hc[s + 2]) begin
          ++expPasses[4][s + 2];
          ++expCovers;
        end
        else if (s + 2 <= END) ++expFails[4][s + 2];
        if (ha[s]) ++expPasses[5][s];
        else if (s + 1 <= END && !hc[s + 1]) ++expPasses[5][s + 1];
        else if (s + 1 <= END) ++expFails[5][s + 1];
        begin
          // Rows 6 and 7: the first two a from s, and their consequents
          int m[2];
          int nm;
          int failt;
          int failev;
          int passt;
          bit decided;
          nm = 0;
          for (int u = s; u <= END && nm < 2; ++u) begin
            if (ha[u]) begin
              m[nm] = u;
              ++nm;
            end
          end
          failt = -1;
          failev = -1;
          passt = nm == 2 ? m[1] : -1;
          decided = 1;
          for (int i = 0; i < nm; ++i) begin
            t = untilEnd(m[i], 0, holds);
            if (t >= 0 && holds && (failt < 0 || t < failt)) failt = t;
            if (t < 0) decided = 0;
            else if (!holds && t > passt) passt = t;
            for (int u = m[i]; u <= END; ++u) begin
              if (hc[u]) begin
                if (failev < 0 || u < failev) failev = u;
                break;
              end
            end
          end
          if (failt >= 0) ++expFails[6][failt];
          else if (decided && passt >= 0) ++expPasses[6][passt];
          if (failev >= 0) ++expFails[7][failev];
        end
        if (!ha[s]) begin
          ++expPasses[3][s];
          continue;
        end
        t = untilEnd(s, 0, holds);
        if (t >= 0 && holds) ++expFails[0][t];
        if (t >= 0) begin
          if (holds) ++expPasses[3][t];
          else ++expFails[3][t];
        end
        t = untilEnd(s + 1, 0, holds);
        if (t >= 0 && holds) ++expFails[1][t];
        t = untilEnd(s, 1, holds);
        if (t >= 0 && holds) ++expFails[2][t];
      end
      for (int r = 0; r < ROWS; ++r) begin
        for (int t = 0; t <= END; ++t) begin
          // Row 7, a negated s_eventually, passes on no tick before the end of simulation
          if (fails[r][t] != expFails[r][t]
              || (r >= 3 && r != 7 && passes[r][t] != expPasses[r][t])) begin
            $write("row %0d tick %0d\n", r, t);
            `checkd(fails[r][t], expFails[r][t]);
            if (r >= 3 && r != 7) `checkd(passes[r][t], expPasses[r][t]);
          end
        end
      end
      // The pass statement of the cover runs on each success of row 4, a vacuous one too
      // (IEEE 1800-2023 16.14.3), and its nonvacuous ones are those covered
      rowPasses = 0;
      for (int t = 0; t <= END; ++t) rowPasses += expPasses[4][t];
      `checkd(covers, rowPasses);
      `checkd(expCovers, 40);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
