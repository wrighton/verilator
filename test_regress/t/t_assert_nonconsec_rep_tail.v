// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A nonconsecutive repetition ending a property succeeds an attempt once, at its first match,
// as b[->M] would, not again at each later tick until b holds (IEEE 1800-2023 16.9.2)
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic a = 0, b = 0, d = 0, e = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= (cyc % 3) == 0;
    b <= (cyc % 4) == 1;
    d <= (cyc % 5) != 4;
    e <= (cyc % 9) == 0;
    if (cyc == 100) $finish;
  end

  // Overlapping attempts, as a consequent's last element
  int pass1 = 0, fail1 = 0;
  assert property (@(posedge clk) a |=> d ##1 b [= 3]) ++pass1;
  else ++fail1;
  int pass2 = 0, fail2 = 0;
  assert property (@(posedge clk) a |=> d ##1 b [= 1:3]) ++pass2;
  else ++fail2;
  int pass3 = 0, fail3 = 0;
  assert property (@(posedge clk) a |=> d ##1 b [= 2:2]) ++pass3;
  else ++fail3;
  // A cover counts each attempt once, but attempts matching on one tick once, the per-tick
  // limit of the NFA, so these attempts do not overlap
  int cover1 = 0;
  cover property (@(posedge clk) e ##1 b [= 2]) ++cover1;
  int cover2 = 0;
  cover property (@(posedge clk) e ##1 b [= 1:3]) ++cover2;

  final begin
    `checkd(pass1, 91);
    `checkd(fail1, 7);
    `checkd(pass2, 92);
    `checkd(fail2, 7);
    `checkd(pass3, 92);
    `checkd(fail3, 7);
    `checkd(cover1, 11);
    `checkd(cover2, 11);
    $write("*-* All Finished *-*\n");
  end
endmodule
