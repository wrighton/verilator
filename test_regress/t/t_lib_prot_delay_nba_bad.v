// DESCRIPTION: Verilator: Verilog Test module
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// Its only delay is the intra-assignment delay of a nonblocking assignment
module secret_impl (
    input bit clk,
    input int d,
    output int q
);
  always @(posedge clk) q <= #1 d;
endmodule
