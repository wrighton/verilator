// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// Several attempts of an implication can pass or fail on one tick, each running its action
// (IEEE 1800-2023 16.9.2, 16.12.3, 16.12.7, 16.14.1, 16.14.3): each check is the number of
// attempts passing or failing on each tick, and of a cover the number covered.
module t (
    input clk
);
  localparam int NPROP = 18;
  localparam int END = 100;
  int cyc = 0;
  int tick = 0;  // cyc of the tick an action runs on
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[9] | crc[11];
  wire c = crc[13] & crc[14];
  wire e = crc[20] | crc[21] | crc[22];
  int gotp[NPROP][END + 8];
  int gotf[NPROP][END + 8];
  int expp[NPROP][END + 8];
  int expf[NPROP][END + 8];

  function automatic void pass(int i);
    if (tick < END) ++gotp[i][tick];
  endfunction
  function automatic void fail(int i);
    if (tick < END) ++gotf[i][tick];
  endfunction

  // verilog_format: off
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (b ##1 c)) pass(0); else fail(0);
  assert property (@(posedge clk) disable iff (cyc > END) a |=> not (a ##1 b)) pass(1); else fail(1);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (e until b)) pass(2); else fail(2);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (e until b)) pass(3); else fail(3);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (e until_with b)) pass(4); else fail(4);
  cover property (@(posedge clk) disable iff (cyc > END) a |=> not (a ##1 b)) pass(5);
  cover property (@(posedge clk) disable iff (cyc > END) a |-> (e until b)) pass(6);
  cover property (@(posedge clk) disable iff (cyc > END) a |=> b [-> 2]) pass(7);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (b [-> 2])) pass(8); else fail(8);
  assert property (@(posedge clk) disable iff (cyc > END) a |=> not (b [-> 2])) pass(9); else fail(9);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (b [-> 1:2])) pass(10); else fail(10);
  assert property (@(posedge clk) disable iff (cyc > END) a |=> not (b [-> 2:3])) pass(11); else fail(11);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (b [* 1:2])) pass(12); else fail(12);
  assert property (@(posedge clk) disable iff (cyc > END) a |-> not (b [* 2:$])) pass(13); else fail(13);
  assert property (@(posedge clk) disable iff (cyc > END) a [-> 2] |=> c) pass(14); else fail(14);
  assert property (@(posedge clk) disable iff (cyc > END) (b ##1 a [-> 2]) |=> c) pass(15); else fail(15);
  assert property (@(posedge clk) disable iff (cyc > END) a [-> 2] |=> (c ##1 b)) pass(16); else fail(16);
  assert property (@(posedge clk) disable iff (cyc > END) (a [-> 2] ##1 b) |=> c) pass(17); else fail(17);
  // verilog_format: on

  bit ha[END + 8], hb[END + 8], hc[END + 8], he[END + 8];
  // The tick of the second 'a' from tick s, if before the end of the history
  function automatic int nthA(int s);
    for (int t = s, n = 0; t < END + 5; ++t) begin
      if (ha[t] && ++n == 2) return t;
    end
    return -1;
  endfunction
  always @(negedge clk) tick <= cyc;
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      he[cyc] = e;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 6) begin
      for (int s = 0; s < END; ++s) begin
        if (!ha[s]) begin
          for (int i = 0; i < 5; ++i) ++expp[i][s];
          for (int i = 8; i < 14; ++i) ++expp[i][s];
          continue;
        end
        if (!hb[s]) ++expp[0][s];
        else if (!hc[s + 1]) ++expp[0][s + 1];
        else ++expf[0][s + 1];
        if (!ha[s + 1]) begin
          ++expp[1][s + 1];
          ++expp[5][s + 1];
        end else if (!hb[s + 2]) begin
          ++expp[1][s + 2];
          ++expp[5][s + 2];
        end else begin
          ++expf[1][s + 2];
        end
        for (int t = s; t < END + 8; ++t) begin
          if (hb[t]) begin
            ++expp[2][t];
            ++expf[3][t];
            ++expp[6][t];
            break;
          end
          if (!he[t]) begin
            ++expf[2][t];
            ++expp[3][t];
            break;
          end
        end
        for (int t = s + 1, n = 0; t < END + 8; ++t) begin
          if (hb[t] && ++n == 2) begin
            ++expp[7][t];
            ++expf[9][t];
            break;
          end
        end
        for (int t = s, n = 0; t < END + 8; ++t) begin
          if (hb[t] && ++n == 2) begin
            ++expf[8][t];
            break;
          end
        end
        // A negated repetition of a range of counts fails on its first match, of its least
        for (int t = s; t < END + 8; ++t) begin
          if (hb[t]) begin
            ++expf[10][t];
            break;
          end
        end
        for (int t = s + 1, n = 0; t < END + 8; ++t) begin
          if (hb[t] && ++n == 2) begin
            ++expf[11][t];
            break;
          end
        end
        if (hb[s]) ++expf[12][s];
        else ++expp[12][s];
        if (hb[s] && hb[s + 1]) ++expf[13][s + 1];
        else ++expp[13][hb[s] ? s + 1 : s];
        for (int t = s; t < END + 8; ++t) begin
          if (!he[t]) begin
            ++expp[4][t];
            break;
          end
          if (hb[t]) begin
            ++expf[4][t];
            break;
          end
        end
      end
      // An attempt waiting in a goto repetition antecedent with others passes or fails on
      // its own, vacuously where its antecedent does not match
      for (int s = 0; s < END; ++s) begin
        automatic int m = nthA(s);
        if (m >= 0 && !hc[m + 1]) ++expf[14][m + 1];
        else if (m >= 0) ++expp[14][m + 1];
        if (m >= 0 && !hc[m + 1]) ++expf[16][m + 1];
        else if (m >= 0 && !hb[m + 2]) ++expf[16][m + 2];
        else if (m >= 0) ++expp[16][m + 2];
        if (m >= 0 && !hb[m + 1]) ++expp[17][m + 1];
        else if (m >= 0 && !hc[m + 2]) ++expf[17][m + 2];
        else if (m >= 0) ++expp[17][m + 2];
        m = hb[s] ? nthA(s + 1) : -1;
        if (!hb[s]) ++expp[15][s];
        else if (m >= 0 && !hc[m + 1]) ++expf[15][m + 1];
        else if (m >= 0) ++expp[15][m + 1];
      end
      for (int i = 0; i < NPROP; ++i) begin
        for (int s = 0; s < END; ++s) begin
          `checkd(gotp[i][s], expp[i][s]);
          `checkd(gotf[i][s], expf[i][s]);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
