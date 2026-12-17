// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of a negated property pending at the end of simulation fails there as of the
// assertion controls at the end of the time step of its tick, also after a control a process of
// the tick's edge calls in a later region (IEEE 1800-2023 20.11), as after a '#0' or a
// nonblocking assignment; a control called after that time step does not change it

module pend #(
    parameter string TAG = ""
) (
    input clk
);
  assert property (@(posedge clk) not (1'b1 |-> ##3 1'b0))
  else $display("%s", TAG);
endmodule

module t;
  logic clk = 0;
  int n = 0;

  // Fail at the end once for each tick
  pend #(.TAG("EOS_PLAIN")) u_plain (.*);
  // Of the first tick only, the control coming after its time step
  pend #(.TAG("EOS_BETWEEN")) u_between (.*);
  // Fail at the end for the first tick only, whose fail action a '#0' turns on
  pend #(.TAG("EOS_FAILON_LATE")) u_failon (.*);
  // Of the second tick only
  pend #(.TAG("EOS_OFF_LATE")) u_off (.*);
  pend #(.TAG("EOS_FAILOFF_LATE")) u_failoff (.*);
  pend #(.TAG("EOS_OFF_NBA")) u_nba (.*);

  always @(posedge clk) begin
    if ($time == 1) begin
      #0;
      $assertoff(0, u_off);
      $assertfailoff(0, u_failoff);
      $assertfailon(0, u_failon);
      n <= 1;
    end
  end
  always @(n) if (n == 1) $assertoff(0, u_nba);

  initial begin
    $assertfailoff(0, u_failon);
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
