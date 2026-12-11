// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0x exp=%0x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module pass_through (
    input wire [7:0] i,
    output wire [7:0] o
);
  assign o = i;
endmodule

module t;
  // Test: instance array input connected to an unpacked slice at a variable position
  wire [7:0] rd_source[0:3];
  assign rd_source = '{8'h11, 8'h22, 8'h33, 8'h44};
  int rd_first = 2;
  wire [7:0] rd_sink[0:1];
  pass_through readers[0:1] (
      .i(rd_source[rd_first+:2]),
      .o(rd_sink)
  );

  // Test: instance array output connected to an unpacked slice at a variable position
  wire [7:0] wr_source[0:1];
  assign wr_source = '{8'h55, 8'h66};
  int wr_first = 2;
  wire [7:0] wr_sink[0:3];
  pass_through writers[0:1] (
      .i(wr_source),
      .o(wr_sink[wr_first+:2])
  );

  initial begin
    #1;
    `checkh(rd_sink[0], 8'h33);
    `checkh(rd_sink[1], 8'h44);
    `checkh(wr_sink[2], 8'h55);
    `checkh(wr_sink[3], 8'h66);
    rd_first = 1;
    #1;
    `checkh(rd_sink[0], 8'h22);
    `checkh(rd_sink[1], 8'h33);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
