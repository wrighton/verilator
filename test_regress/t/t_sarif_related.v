// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A warning with two related locations

module t (
    input clk1,
    input clk2
);
  logic multidriven;
  always_ff @(posedge clk1) multidriven <= '1;
  always_ff @(posedge clk2) multidriven <= '0;
endmodule
