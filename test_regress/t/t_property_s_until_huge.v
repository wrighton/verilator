// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The time of the last tick is exact, also beyond the integers a double holds, so a $finish
// after it is not on it (IEEE 1800-2023 16.12.12, F.5.3)

`timescale 1ps / 1ps

module t;
  logic clk = 0;
  bit b = 0;

  assert property (@(posedge clk) 1 s_until b)
  else $display("[%0t] s_until failed", $time);

  initial begin
    #(64'd9007199254740992) clk = 1;
    b = 1;
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
