// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill ends the pending attempts of a repetition after a ranged delay too long to
// check with a state for each iteration, also too long to count with a bit for each tick, but
// not one starting after it (IEEE 1800-2023 20.11)
module t;
  localparam realtime HALF = 5;
  logic clk = 0;
  always #HALF clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire b = cyc == 5 || cyc == 20 || cyc == 30;
  wire c = 1'b0;
  int fails;
  int failTicks[$];
  assert property (@(posedge clk) b |-> ##[0:1] c [* 40])
  else begin
    ++fails;
    failTicks.push_back($sampled(cyc));
  end
  int longFails;
  int longFailTicks[$];
  assert property (@(posedge clk) b |-> ##[0:1] c [* 5000])
  else begin
    ++longFails;
    longFailTicks.push_back($sampled(cyc));
  end

  initial begin
    // After the attempt of tick 5, before its fail on tick 6
    #(12 * HALF);
    $assertkill;
    $asserton;
    // Before the attempt of tick 30
    #(48 * HALF);
    $assertkill;
    $asserton;
  end

  initial begin
    #(100 * HALF);
    `checkd(fails, 2);
    `checkd(failTicks[0], 21);
    `checkd(failTicks[1], 31);
    `checkd(longFails, 2);
    `checkd(longFailTicks[0], 21);
    `checkd(longFailTicks[1], 31);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
