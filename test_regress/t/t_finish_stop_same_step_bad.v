// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An error in the time step of a $finish fails the run, whichever process runs first
module t;
  bit clk;
  initial #1 clk = 1;
  always @(posedge clk) $finish;
  always @(posedge clk) $stop;
endmodule
