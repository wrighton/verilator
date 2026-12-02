// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A reject_on ending the only attempt waiting in `c ##[2:$] d` leaves no attempt to match a later
// d (IEEE 1800-2023 16.12.14)

module t (
    input clk
);
  int cyc = 0;
  // c on tick 0, the abort on tick 3 while the attempt waits for d, d on tick 5
  wire c = cyc == 0;
  wire f = cyc == 3;
  wire d = cyc == 5;

  int passes = 0, covers = 0;
  // No attempt passes: the one of tick 0 is rejected on tick 3, and no other has c
  assert property (@(posedge clk) reject_on (f) (c ##[2:$] d)) ++passes;
  cover property (@(posedge clk) reject_on (f) (c ##[2:$] d)) ++covers;

  always @(posedge clk) begin
    ++cyc;
    if (cyc == 8) begin
      `checkd(passes, 0);
      `checkd(covers, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
