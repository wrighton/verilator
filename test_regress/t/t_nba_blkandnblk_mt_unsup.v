// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input logic a,
    input logic d,
    output logic b
);

  // A blocking write in an always procedure, and a nonblocking assignment: unsupported with
  // multiple threads
  always @(a) b = a;
  always @(posedge clk) b <= d;

endmodule
