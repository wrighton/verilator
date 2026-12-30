// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module Reader (
    input wire [3:0] in,
    output wire [3:0] out
);
  /*verilator no_inline_module*/
  assign out = in;
endmodule

module PadReader (
    inout wire [3:0] pad,
    output wire [3:0] out
);
  assign out = pad;
endmodule

module t (
    input clk,
    input en,
    input [3:0] drive,
    inout wire [3:0] rd,
    inout wire [3:0] io,
    inout wire [69:0] wide,
    output wire [3:0] rd_o,
    output wire [1:0] part_o,
    output wire [3:0] copy_o,
    output wire [3:0] sub0_o,
    output wire [3:0] sub1_o,
    output wire [3:0] pad_o,
    output logic [3:0] ff_o,
    output wire [3:0] io_o,
    output wire [69:0] wide_o
);

  // Only read by the design
  assign rd_o = rd;
  assign part_o = rd[2:1];
  wire [3:0] copy0 = rd;
  wire [3:0] copy1 = copy0;
  assign copy_o = copy1;
  Reader sub0 (
      .in(rd),
      .out(sub0_o)
  );
  Reader sub1 (
      .in(rd),
      .out(sub1_o)
  );
  PadReader pad (
      .pad(rd),
      .out(pad_o)
  );
  always_ff @(posedge clk) ff_o <= rd;

  // Also driven by the design, if enabled
  assign io = en ? drive : 4'bz;
  assign io_o = io;

  assign wide_o = wide;

endmodule
