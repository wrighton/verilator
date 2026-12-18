// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish within a time unit after the last tick is not on that tick, so an attempt of s_until
// pending there fails, its right operand rising after the tick (IEEE 1800-2023 16.12.12, F.5.3)

`timescale 1ns / 1ps

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  assert property (@(posedge clk) h s_until b)
  else $display("[%0t] s_until failed", $time);

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    #5 clk = 1;
    #0.2 b = 1;
    #0.1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
