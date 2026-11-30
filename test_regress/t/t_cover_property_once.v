// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover property counts an attempt at most once, on the tick it succeeds
// (IEEE 1800-2023 16.14.3), also where the sequence ending it matches again later. Its pass
// statement runs on a vacuous success too, on the tick the antecedent does not match.
module t (
    input clk
);
  localparam int CYCLES = 200;
  localparam int ROWS = 6;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0];
  wire b = crc[4] || crc[5];
  wire c = crc[8] || crc[9];
  wire d = crc[12];

  bit ha[CYCLES], hb[CYCLES], hc[CYCLES], hd[CYCLES];
  int covers[ROWS][CYCLES];

  // A repetition range ending the property, after a fixed delay
  cover property (@(posedge clk) a ##1 c [* 1:4]) covers[0][$sampled(cyc)]++;
  // Ending an overlapping and a non-overlapping consequent
  cover property (@(posedge clk) a |-> c [* 2:3]) covers[1][$sampled(cyc)]++;
  cover property (@(posedge clk) a |=> b ##1 c [* 1:3]) covers[2][$sampled(cyc)]++;
  // After a longer fixed prefix
  cover property (@(posedge clk) b ##2 c [* 2:4]) covers[3][$sampled(cyc)]++;
  // Ending a nested implication
  cover property (@(posedge clk) a |-> (b |=> c [* 1:2])) covers[4][$sampled(cyc)]++;
  // A repetition range of one count, as before
  cover property (@(posedge clk) a ##1 d [* 2:2]) covers[5][$sampled(cyc)]++;

  always @(posedge clk) begin
    if (cyc < CYCLES) begin
      ha[cyc] <= a;
      hb[cyc] <= b;
      hc[cyc] <= c;
      hd[cyc] <= d;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES) begin
      for (int t = 0; t + 4 < CYCLES - 1; ++t) begin
        int exp[ROWS];
        exp = '{default: 0};
        // Each attempt succeeds once, at the end of the first match of its tail
        for (int s = 0; s <= t; ++s) begin
          if (s + 1 == t && ha[s] && hc[s + 1]) ++exp[0];
          if (s + 1 == t && ha[s] && hc[s] && hc[s + 1]) ++exp[1];
          if (s + 2 == t && ha[s] && hb[s + 1] && hc[s + 2]) ++exp[2];
          if (s + 3 == t && hb[s] && hc[s + 2] && hc[s + 3]) ++exp[3];
          if (s + 1 == t && ha[s] && hb[s] && hc[s + 1]) ++exp[4];
          if (s == t && !ha[s]) begin
            ++exp[1];
            ++exp[2];
          end
          if (s == t && !(ha[s] && hb[s])) ++exp[4];
          if (s + 2 == t && ha[s] && hd[s + 1] && hd[s + 2]) ++exp[5];
        end
        for (int r = 0; r < ROWS; ++r) begin
          if (covers[r][t] != exp[r]) begin
            $write("row %0d tick %0d\n", r, t);
            `checkd(covers[r][t], exp[r]);
          end
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
