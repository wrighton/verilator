// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module tbi_rebuild_blk (
    output int got
);
  /*verilator hier_block*/
`ifdef TBI_REBUILD_ON
  assign got = 91;
`else
  assign got = 23;
`endif
endmodule
