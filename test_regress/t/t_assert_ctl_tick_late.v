// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt starts, and its fail action is on or off, as the assertion controls are in the
// Observed region of its tick (IEEE 1800-2023 20.11): after a control a process of the tick's
// edge calls in a later region, as after a '#0' or a nonblocking assignment, but not after one
// called in a later time step, or in the Reactive region, as by a process an action block
// resumes. An attempt of a negated property pending at the end of simulation fails there as of
// its start. Each line counts as an instance's failure at the end, in no order.

module pend #(
    parameter string TAG = ""
) (
    input clk
);
  assert property (@(posedge clk) not (1'b1 |-> ##3 1'b1))
  else $display("%s", TAG);
endmodule

module t;
  logic clk = 0;
  int n = 0;
  event e;

  // Once for each tick
  pend #(.TAG("EOS_PLAIN")) u_plain (.*);
  // Of the first tick only, the control coming after its time step
  pend #(.TAG("EOS_BETWEEN")) u_between (.*);
  // Of the first tick only, whose fail action a '#0' turns on
  pend #(.TAG("EOS_FAILON_LATE")) u_failon (.*);
  // Of the second tick only
  pend #(.TAG("EOS_OFF_LATE")) u_off (.*);
  pend #(.TAG("EOS_FAILOFF_LATE")) u_failoff (.*);
  pend #(.TAG("EOS_OFF_NBA")) u_nba (.*);
  // Of both ticks, turned on after a '#0' or a nonblocking assignment of the first
  pend #(.TAG("EOS_ON_LATE")) u_on (.*);
  pend #(.TAG("EOS_ON_NBA")) u_onnba (.*);
  // Of the second tick only, whose fail action a process of the Reactive region turns on
  pend #(.TAG("EOS_FAILON_REACTIVE")) u_reactive (.*);

  assert property (@(posedge clk) 1'b1)->e;
  initial begin
    @e;
    $assertfailon(0, u_reactive);
  end

  always @(posedge clk) begin
    if ($time == 1) begin
      #0;
      $assertoff(0, u_off);
      $assertfailoff(0, u_failoff);
      $assertfailon(0, u_failon);
      $asserton(0, u_on);
      n <= 1;
    end
  end
  always @(n) begin
    if (n == 1) begin
      $assertoff(0, u_nba);
      $asserton(0, u_onnba);
    end
  end

  initial begin
    $assertfailoff(0, u_failon);
    $assertoff(0, u_on);
    $assertoff(0, u_onnba);
    $assertfailoff(0, u_reactive);
    #1 clk = 1;
    #1 clk = 0;
    $assertoff(0, u_between);
    $asserton(0, u_off);
    $assertfailon(0, u_failoff);
    $asserton(0, u_nba);
    $assertfailoff(0, u_failon);
    #1 clk = 1;
    #1 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
