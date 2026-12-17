// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A negated consequent still pending at the end of simulation fails there, once for each
// attempt, also after an antecedent of several matches, where its operand is a weak property,
// which holds there (IEEE 1800-2023 16.12.3, F.5.3); not where it is a sequence, whose negation
// passes there by the fork's end-of-simulation exception for it

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 6) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  // The antecedent of each attempt, of ticks 0 to 6, matches by tick 6; its obligations, of a
  // sequence matching on no tick before the end, are pending there, and pass
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> not (1'b1 ##[1:20] (cyc == 100)))
  else $display("EOS_NEGATED_GOTO");
  // Those of a negated weak until fail, but not of a negated strong one, whose operand fails
  // there
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |-> not ((cyc < 200) until (cyc == 100)))
  else $display("EOS_NEGATED_UNTIL");
  assert property (@(posedge clk) (cyc >= 3) [-> 1:2] |->
                   not ((cyc < 200) s_until (cyc == 100)))
  else $display("EOS_NEGATED_S_UNTIL");
endmodule
