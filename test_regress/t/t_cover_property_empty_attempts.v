// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover property of a sequence or a consequent of a repetition range of an empty match covers
// an attempt once, at its first match (IEEE 1800-2023 16.9.2.1, 16.14.3), not again at a longer
// match, and runs its pass statement on a vacuous success too. Each tick's pass statements are
// checked against a model of each attempt.
module t (
    input clk
);
  localparam int END = 90;
  localparam int ROWS = 7;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  bit ha[END + 8], hb[END + 8], hc[END + 8], hd[END + 8];
  int got[ROWS][END + 1];
  cover property (@(posedge clk) disable iff (cyc > END) c |-> b ##1 a [*0:1])
    ++got[0][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) c |=> b ##1 a [*0:2])
    ++got[1][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a [*0:1] ##1 b)
    ++got[2][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) c |-> b ##1 a [*0:2] ##1 d)
    ++got[3][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) b ##1 a [*0:1]) ++got[4][$sampled(cyc)];
  cover property (@(posedge clk) disable iff (cyc > END) c |-> a ##0 (b [*0:1] ##1 d))
    ++got[5][$sampled(cyc)];
  // A range of no empty match, covered so before
  cover property (@(posedge clk) disable iff (cyc > END) c |-> b [*2:4]) ++got[6][$sampled(cyc)];

  // The tick of the first match of an attempt of the row from s, or -1 if none
  function automatic int firstMatch(input int row, input int s);
    case (row)
      // b ##1 a [*0:1] matches empty a as b
      0: return hc[s] && hb[s] ? s : -1;
      1: return hc[s] && hb[s + 1] ? s + 1 : -1;
      // a [*0:1] ##1 b matches empty a as b
      2: begin
        if (!hc[s]) return -1;
        if (hb[s]) return s;
        return ha[s] && hb[s + 1] ? s + 1 : -1;
      end
      // (b ##1 a [*0:2]) ##1 d: b ##1 a [*0:2] ends on s, s+1 or s+2
      3: begin
        if (!hc[s] || !hb[s]) return -1;
        if (hd[s + 1]) return s + 1;
        if (!ha[s + 1]) return -1;
        if (hd[s + 2]) return s + 2;
        return ha[s + 2] && hd[s + 3] ? s + 3 : -1;
      end
      4: return hb[s] ? s : -1;
      // b [*0:1] ##1 d matches empty b as d
      5: begin
        if (!hc[s] || !ha[s]) return -1;
        if (hd[s]) return s;
        return hb[s] && hd[s + 1] ? s + 1 : -1;
      end
      default: begin
        if (!hc[s] || !hb[s]) return -1;
        return hb[s + 1] ? s + 1 : -1;
      end
    endcase
  endfunction

  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 7) begin
      int exp[ROWS][END + 1];
      int total[ROWS];
      for (int i = 0; i < ROWS; ++i) begin
        for (int s = 0; s <= END; ++s) begin
          int m;
          m = firstMatch(i, s);
          if (m >= 0 && m <= END) ++exp[i][m];
          // An implication of a consequent of fixed checks succeeds vacuously on the start tick
          // of an attempt without c
          if (i == 6 && !hc[s]) ++exp[i][s];
        end
      end
      for (int i = 0; i < ROWS; ++i) begin
        total[i] = 0;
        for (int k = 0; k <= END; ++k) begin
          `checkd(got[i][k], exp[i][k]);
          total[i] += exp[i][k];
        end
        // Each row covers
        if (total[i] == 0) `stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
