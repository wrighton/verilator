// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A cover property of an 'or' of sequences covers an attempt once, at its first match (IEEE
// 1800-2023 16.14.3), also when the operands end in ranged delays. The only attempt starts on
// tick 1, with b on tick 2 and c and d on tick 3.
module t;
  logic clk = 0;
  int cyc = 0;
  bit a, b, c, d;
  int covers[4];
  int passes = 0;
  int passTicks = 0;
  always @(negedge clk) cyc <= cyc + 1;
  always @(cyc) begin
    a = cyc == 1;
    b = cyc == 2;
    c = cyc == 3;
    d = cyc == 3;
  end
  cover property (@(posedge clk) (a ##[1:2] b) or (a ##[1:2] b)) ++covers[0];
  cover property (@(posedge clk) (a ##[1:2] b) or (a ##[2:3] d)) ++covers[1];
  cover property (@(posedge clk) (a ##1 b) or (a ##2 c)) ++covers[2];
  cover property (@(posedge clk) (a ##[1:2] c) or (a ##[1:2] d)) ++covers[3];
  // Known limit: an asserted 'or' beyond the limits of the tracking per attempt keeps the
  // passes of an operand ending in a ranged delay on the last tick of its window, so the
  // attempt on tick 1 passes on no tick, where it passes on tick 2. The other passes are
  // vacuous, one on each tick.
  assert property (@(posedge clk) a |-> (##[1:5] b) or (##[2:6] c)) begin
    ++passes;
    passTicks += $sampled(cyc);
  end

  initial begin
    repeat (12) #5 clk = ~clk;
    for (int i = 0; i < 4; ++i) `checkd(covers[i], 1);
    `checkd(passes, 5);
    `checkd(passTicks, 14);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
