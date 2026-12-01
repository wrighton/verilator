// DESCRIPTION: Verilator: Disable iff of an implication with a nonconsecutive repetition antecedent
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// An attempt is disabled, so neither fails nor passes, when its disable condition holds at any
// tick while it runs (IEEE 1800-2023 16.12), including within the matches of x[=N]. Vacuous
// passes are off, so every count below is of attempts that would otherwise have decided.
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int t = 0;
  bit a, b, g, a2, b2, g2;
  // The attempt of tick 0 is within its matches when g holds on tick 2 only; b fails on tick 4
  // and the matches would end, passing, on tick 7
  // The attempt of tick 5 starts while g2 holds, on ticks 5 and 6, and fails on tick 8
  always @(negedge clk) t <= t + 1;
  always @(t) begin
    a = t == 0 || t == 7;
    b = t != 4;
    g = t == 2;
    a2 = t == 5 || t == 11;
    b2 = t != 8;
    g2 = t == 5 || t == 6;
  end
  int f0 = 0, p0 = 0, f1 = 0, p1 = 0, f2 = 0, f3 = 0, f4 = 0, p5 = 0, p6 = 0;
  wire b3 = t != 99;
  initial $assertvacuousoff;
  assert property (@(posedge clk) disable iff (g) a [= 1] |-> b) ++p0;
  else ++f0;
  assert property (@(posedge clk) disable iff (g) a [= 1] |=> b) ++p1;
  else ++f1;
  assert property (@(posedge clk) disable iff (g2) a2 [= 1] |-> b2)
  else ++f2;
  assert property (@(posedge clk) disable iff (g2) a2 [-> 1] ##3 1 |-> b2)
  else ++f3;
  assert property (@(posedge clk) disable iff (g2) a2 |-> ##3 b2)
  else ++f4;
  // The matches of the attempt of tick 0 end on tick 7, after g held: no pass
  assert property (@(posedge clk) disable iff (g) a [= 1] |-> b3)
    if (t <= 7) ++p5;
  assert property (@(posedge clk) disable iff (g) a [= 1] |=> b3)
    if (t <= 7) ++p6;
  initial begin
    repeat (16) @(negedge clk);
    `checkd(f0, 0);
    `checkd(p0, 0);
    `checkd(f1, 0);
    `checkd(p1, 0);
    `checkd(f2, 0);
    `checkd(f3, 0);
    `checkd(f4, 0);
    `checkd(p5, 0);
    `checkd(p6, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
