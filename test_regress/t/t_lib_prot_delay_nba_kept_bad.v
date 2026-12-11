// DESCRIPTION: Verilator: Verilog Test module
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// Its only delay is the intra-assignment delay of a nonblocking assignment skipping unchanged
// updates: still rejected, as the update is still scheduled when its value changes
module secret_impl (
    input bit clk,
    input int d,
    output int q
);
  int r;
  always @(posedge clk) r <= #1 d;
  assign q = r;
endmodule
