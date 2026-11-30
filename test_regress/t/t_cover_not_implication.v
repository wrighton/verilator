// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// 'not p' succeeds where p fails (IEEE 1800-2023 16.12.3): a cover of a negated implication
// counts its failures, not the attempts where it would succeed vacuously. The pass statement
// of a cover also runs on a vacuous success of the cover's property (16.14.3).
module t (
    input clk
);
  localparam int CYCLES = 200;
  localparam int ROWS = 5;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;

  wire a = crc[0] || crc[1];
  wire b = crc[4];
  wire c = crc[8] || crc[9];

  bit ha[CYCLES], hb[CYCLES], hc[CYCLES];
  int covers[ROWS][CYCLES];

  cover property (@(posedge clk) not (b |-> c)) covers[0][$sampled(cyc)]++;
  cover property (@(posedge clk) not (b |=> c)) covers[1][$sampled(cyc)]++;
  // Under an implication, and negated twice
  cover property (@(posedge clk) a |-> not (b |-> c)) covers[2][$sampled(cyc)]++;
  cover property (@(posedge clk) not (not (b |-> c))) covers[3][$sampled(cyc)]++;
  // Not negated, as before: also where the antecedent does not hold
  cover property (@(posedge clk) b |-> c) covers[4][$sampled(cyc)]++;

  always @(posedge clk) begin
    if (cyc < CYCLES) begin
      ha[cyc] <= a;
      hb[cyc] <= b;
      hc[cyc] <= c;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == CYCLES) begin
      for (int t = 1; t < CYCLES - 1; ++t) begin
        int exp[ROWS];
        exp[0] = (hb[t] && !hc[t]) ? 1 : 0;
        exp[1] = (hb[t - 1] && !hc[t]) ? 1 : 0;
        exp[2] = (!ha[t] || (hb[t] && !hc[t])) ? 1 : 0;
        exp[3] = (!hb[t] || hc[t]) ? 1 : 0;
        exp[4] = (!hb[t] || hc[t]) ? 1 : 0;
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
