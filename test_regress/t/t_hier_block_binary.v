// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop

// Drives the clock of t, as the main of --binary drives no top-level input
module top;
  logic clk = 0;
  t u_t (.clk(clk));
  initial begin
    repeat (100) #1 clk = !clk;
    `stop;  // t finishes earlier
  end
endmodule
