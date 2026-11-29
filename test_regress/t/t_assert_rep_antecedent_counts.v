// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An antecedent that may end more than once per attempt: each attempt passes or fails once, and
// the cover counts the attempts passing nonvacuously (see the Assertions section of the guide)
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
    `checkd(pass1, 32);
    `checkd(fail1, 39);
    `checkd(pass2, 52);
    `checkd(fail2, 23);
    `checkd(pass3, 67);
    `checkd(fail3, 8);
    `checkd(cover1, 32);
    `checkd(cover2, 52);
    $write("*-* All Finished *-*\n");
  end
endmodule
