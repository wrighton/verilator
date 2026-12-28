// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`ifdef TEST_BLK
module `TEST_NAME (
    input clk,
    input [7:0] a,
    output logic [7:0] o
);
  logic [7:0] q = 0;
  always_ff @(posedge clk) q <= q + a;
`ifdef TEST_TIME
  assign o = q ^ a ^ 8'($time);
`elsif TEST_PUBLIC
  // C++ code may write it
  logic [7:0] pub  /*verilator public_flat_rw*/ = 0;
  assign o = q ^ a ^ pub;
`else
  assign o = q ^ a;
`endif
endmodule
`else
module t (
    input clk,
    input [7:0] a,
    output [7:0] o
);
  `TEST_NAME u_blk (.*);
endmodule
`endif
