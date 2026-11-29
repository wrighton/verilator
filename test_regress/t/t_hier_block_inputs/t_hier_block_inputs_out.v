// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// Outside the blocks, sharing an instance's parameters with one inside
module tbi_out (
    input nib_t i,
    output logic [7:0] o
);
  typedef nib_t out_nib_t;
  out_nib_t s;
  wire [7:0] bound;  // Driven by a bound instance
  tbi_fifo #(
      .T(out_nib_t)
  ) u_fifo (
      .i(i),
      .o(s)
  );
  assign o = 8'(s) + bound;
endmodule
