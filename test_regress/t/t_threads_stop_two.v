// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Two processes end the simulation in the same time step

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  always_ff @(posedge clk) if ($time > 40) $fatal(1, "first");
  always_ff @(posedge clk) if ($time > 40) $fatal(1, "second");
endmodule
