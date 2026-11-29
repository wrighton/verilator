// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`include "t_hier_block_inputs_g.vh"

module tbi_sub_b (
    input nib_t i,
    output logic [7:0] o
);
  assign o = 8'(i) + `TBI_MAC + `TBI_GUARDED;
endmodule
