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
`ifdef TEST_NO_REUSE
  assign o = a ^ 8'($time);
`else
  logic [7:0] q = 0;
  always_ff @(posedge clk) q <= q + a;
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
