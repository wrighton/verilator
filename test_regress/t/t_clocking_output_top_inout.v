// DESCRIPTION: Verilator: Drives of parts of a top inout that C++ writes without an enable
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input logic clk,
    inout wire [7:0] both
);
  clocking cb @(posedge clk);
    output both;
  endclocking
  always @(cb) cb.both[3:0] <= 4'h3;
endmodule
