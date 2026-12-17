// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An assertion control called in a later time step than a tick does not change the attempt of
// the tick, also within the same unit of a coarser timeunit (IEEE 1800-2023 20.11). An attempt
// of a negated property pending at the end of simulation fails there as of its start. Each line
// counts as an instance's failure at the end, in no order.

`timescale 1ns / 1ps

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

  // Of the three ticks, with the fail action on at their start
  pend #(.TAG("EOS_FAILOFF_AFTER")) u_failoff (.*);
  // Of none, with the fail action off at their start
  pend #(.TAG("EOS_FAILON_AFTER")) u_failon (.*);

  initial begin
    $assertfailoff(0, u_failon);
    // Ticks at 1.25, 3.75 and 6.25
    #1.25 clk = 1;
    #1.25 clk = 0;
    #1.25 clk = 1;
    #1.25 clk = 0;
    #1.25 clk = 1;
    #0.15;
    $assertfailoff(0, u_failoff);
    $assertfailon(0, u_failon);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
