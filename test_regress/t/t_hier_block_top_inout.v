// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module Reader (
    inout wire [7:0] pad,
    output wire [7:0] out
);
  /*verilator hier_block*/
  assign out = pad;
endmodule

module Driver (
    inout wire [7:0] pad,
    input en,
    input [7:0] value,
    output wire [7:0] out
);
  /*verilator hier_block*/
  assign pad = en ? value : 8'bz;
  assign out = pad;
endmodule

module t (
    input en,
    input [7:0] value,
    // The loops through the blocks
    /*verilator lint_off UNOPTFLAT*/
    inout wire [7:0] rd,
    inout wire [7:0] io,
    /*verilator lint_on UNOPTFLAT*/
    output wire [7:0] rd_o,
    output wire [7:0] rd_block_o,
    output wire [7:0] io_o,
    output wire [7:0] io_block_o
);

  // Driven here, read here and in a block
  assign rd = en ? value : 8'bz;
  assign rd_o = rd;
  Reader reader (
      .pad(rd),
      .out(rd_block_o)
  );

  // Driven in a block
  assign io_o = io;
  Driver driver (
      .pad(io),
      .en(en),
      .value(value),
      .out(io_block_o)
  );

endmodule
