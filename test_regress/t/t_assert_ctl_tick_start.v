// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An assertion control called between two ticks applies from the next tick: an attempt starts
// there only if assertions are on, and with the fail action as it is then (IEEE 1800-2023 20.11),
// also for a negated property, whose attempts pending at the end fail there, and for a ranged
// delay

module t;
  logic clk = 0;
  bit a = 1;
  bit b = 1;

  assert property (@(posedge clk) not (nexttime a))
  else $display("[%0t] negated nexttime failed", $time);

  assert property (@(posedge clk) a ##[1:2] b) $display("[%0t] ranged delay passed", $time);

  // A control called by a fail action of an attempt failing at the end, each one pending there
  assert property (@(posedge clk) not (a |-> ##20 b))
  else begin
    $display("[%0t] negated delay failed at the end", $time);
    $assertfailon;
  end

  initial begin
    // Ticks at 1 to 11, every 2
    $assertoff;
    #1 clk = 1;
    #1 clk = 0;
    $asserton;
    #1 clk = 1;
    #1 clk = 0;
    #1 clk = 1;
    #1 clk = 0;
    #1 clk = 1;
    #1 clk = 0;
    $assertoff;
    #1 clk = 1;
    #1 clk = 0;
    $asserton;
    $assertfailoff;
    #1 clk = 1;
    #1 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
