// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An antecedent that may end more than once per attempt: the failures are reported once per
// tick on which some attempt fails, and the pass action and the cover run on each tick on which
// none fails, not once per attempt (see the Assertions section of the guide)
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic a = 0, b = 0, c = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= (cyc % 4) == 1;
    b <= (cyc % 3) != 0;
    c <= (cyc % 5) != 2;
    if (cyc == 80) $finish;
  end

  int pass1 = 0, fail1 = 0;
  assert property (@(posedge clk) a [= 2] ##1 b |-> c) ++pass1;
  else ++fail1;
  int pass2 = 0, fail2 = 0;
  assert property (@(posedge clk) a [-> 1:2] ##2 b |-> c) ++pass2;
  else ++fail2;
  int pass3 = 0, fail3 = 0;
  assert property (@(posedge clk) a [-> 2] ##1 b |-> c) ++pass3;
  else ++fail3;
  int cover1 = 0;
  cover property (@(posedge clk) a [= 2] ##1 b |-> c) ++cover1;
  int cover2 = 0;
  cover property (@(posedge clk) a [-> 1:2] ##2 b |-> c) ++cover2;

  final begin
    // Each attempt passing once and failing once, of its own, would give 32 and 39, 52 and 23,
    // and 67 and 8 passes and failures. Failing on 10, 3 and 2 ticks, they fail once on each.
    `checkd(pass1, 71);
    `checkd(fail1, 10);
    `checkd(pass2, 78);
    `checkd(fail2, 3);
    `checkd(pass3, 79);
    `checkd(fail3, 8);
    `checkd(cover1, 155);
    `checkd(cover2, 80);
    $write("*-* All Finished *-*\n");
  end
endmodule
