// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A named sequence clocked by the default clocking's clock, used without an explicit clock,
// matches on that clock only, also with another clock toggling in between (IEEE 1800-2023
// 16.13.2, 16.16)
module t;
  logic clkA = 0;
  logic clkB = 0;
  int hits = 0;
  int refHits = 0;
  time hitTimes[$];

  default clocking def @(posedge clkB);
  endclocking
  // verilog_format: off  // verible does not support clocking events inside sequence declarations
  sequence onB;
    @(posedge clkB) 1'b1;
  endsequence
  // verilog_format: on

  assert property (1'b1 ##1 onB) begin
    hits++;
    hitTimes.push_back($time);
  end
  assert property (1'b1 ##1 1'b1) refHits++;

  initial begin
    repeat (3) begin
      #2 clkA = 1;
      #2 clkA = 0;
      #2 clkB = 1;
      #2 clkB = 0;
    end
    #5;
    `checkd(hits, 2);
    `checkd(refHits, 2);
    // On the second and third edges of clkB, not on those of clkA
    `checkd(hitTimes[0], 14);
    `checkd(hitTimes[1], 22);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
