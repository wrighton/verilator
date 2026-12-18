// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of s_until and s_until_with decides on a tick of its clock, by the values sampled
// there (IEEE 1800-2023 16.5.1, 16.12.13)

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire h = cyc != 4;
  wire b = cyc == 7;
  int fails = 0, passes = 0, wfails = 0, wpasses = 0;
  int fail_time = 0, pass_time = 0;

  assert property (@(posedge clk) h s_until b) begin
    ++passes;
    pass_time = int'($time);
  end
  else begin
    ++fails;
    fail_time = int'($time);
  end
  // A pass action, which never runs at the end, may wait
  int dpasses = 0, dfails = 0;
  assert property (@(posedge clk) h s_until b) begin
    #1 dpasses = dpasses + 1;
  end
  else begin
    ++dfails;
  end
  assert property (@(posedge clk) h s_until_with b) begin
    ++wpasses;
  end
  else begin
    ++wfails;
  end

  initial begin
    // Ticks at 5, 15, ...; h is low on the tick at 45, b high on the tick at 75
    #80;
    // The attempts of the ticks at 5 to 45 fail on the tick at 45, those of 55 to 75 pass on
    // the tick at 75
    `checkd(fails, 5);
    `checkd(fail_time, 45);
    `checkd(passes, 3);
    `checkd(pass_time, 75);
    `checkd(wfails, 5);
    `checkd(wpasses, 3);
    `checkd(dpasses, 3);
    `checkd(dfails, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
