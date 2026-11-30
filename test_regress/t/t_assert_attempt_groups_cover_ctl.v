// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The pass statement of a cover of attempt groups runs for the attempts started with the pass
// action on, as an attempt executing is not affected by a later action control (IEEE 1800-2023
// 20.11), while its hits count every attempt. The pass action is on for the attempts of the
// ticks 0 to 2, off for those of the ticks 3 to 12, and on again from then on. The attempts of
// the ticks 0 to 2 of the first cover pass on tick 6, with it off, and those of the ticks 0 to
// 12 of the second on tick 16, with it on.

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  int runs1 = 0, runs2 = 0;
  cover property (@(posedge clk) (cyc == 2) [-> 1] |-> (cyc == 6) [-> 1:2]) ++runs1;
  cover property (@(posedge clk) (cyc == 12) [-> 1] |-> (cyc == 16) [-> 1:2]) ++runs2;
  always @(negedge clk) begin
    if (cyc == 3) $assertpassoff;
    if (cyc == 13) $assertpasson;
    if (cyc == 20) begin
      if (runs1 != 3) $stop;
      if (runs2 != 3) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
