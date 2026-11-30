// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The fail and pass actions of attempts of attempt groups follow the action controls at the
// start of each attempt, as an attempt executing is not affected by a later one (IEEE 1800-2023
// 20.11). The 3 attempts of the ticks 0 to 2 of each property fail or pass on tick 6: those of
// the assertions, started with the actions on, after they are turned off on tick 3, those of
// the assumptions, started with them off, not after they are turned on again then. Controls on
// a clock edge are not checked, as an attempt starting on it reads them before they change.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  int assertFails = 0, assumeFails = 0, assertPasses = 0, assumePasses = 0;
  always @(posedge clk) cyc <= cyc + 1;
  initial begin
    // FailOff (9) and PassOff (7) of concurrent assertions (1) of assume directives (4)
    $assertcontrol(9, 1, 4);
    $assertcontrol(7, 1, 4);
    #37;
    // Of assert directives (1), and FailOn (8) and PassOn (6) of assume directives
    $assertcontrol(9, 1, 1);
    $assertcontrol(7, 1, 1);
    $assertcontrol(8, 1, 4);
    $assertcontrol(6, 1, 4);
    #100;
    if (assertFails != 3) $stop;
    if (assumeFails != 0) $stop;
    if (assertPasses != 3) $stop;
    if (assumePasses != 0) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  assert property (@(posedge clk) (cyc == 2) [-> 1:2] |-> ##4 (cyc == 99))
  else ++assertFails;
  assume property (@(posedge clk) (cyc == 2) [-> 1:2] |-> ##4 (cyc == 99))
  else ++assumeFails;
  assert property (@(posedge clk) (cyc == 2) [-> 1] |-> ##4 (cyc == 6)) ++assertPasses;
  assume property (@(posedge clk) (cyc == 2) [-> 1] |-> ##4 (cyc == 6)) ++assumePasses;
endmodule
