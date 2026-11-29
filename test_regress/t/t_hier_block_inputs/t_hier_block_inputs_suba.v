// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module tbi_sub_a (
    input tbi_pkg::word_t i,
    output tbi_pkg::word_t o
);
  wire [7:0] bound;  // Driven by a bound instance
  assign o = tbi_pkg::twice(i) + bound;
endmodule
