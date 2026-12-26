// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables of hierarchical blocks that C++ code writes directly, without changing any input
module flat (
    input [7:0] mask,
    output [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] q  /*verilator public_flat*/ = 0;
  assign y = q ^ mask;
endmodule

module flat_rw (
    input [7:0] mask,
    output [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] q  /*verilator public_flat_rw*/ = 0;
  assign y = q ^ mask;
endmodule

module t (
    input n1,
    input n2,
    output [7:0] y_flat,
    output [7:0] y_flat_rw
);
  // Computed again when n1 and n2 change, with the same value
  wire [7:0] mask = {8{n1 ^ n2}};
  flat u_flat (
      .mask,
      .y(y_flat)
  );
  flat_rw u_flat_rw (
      .mask,
      .y(y_flat_rw)
  );
endmodule
