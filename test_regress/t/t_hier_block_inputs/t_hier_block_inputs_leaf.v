// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block under another
module tbi_leaf (
    input nib_t i,
    output nib_t o
);
  /*verilator hier_block*/
  assign o = i;
endmodule
