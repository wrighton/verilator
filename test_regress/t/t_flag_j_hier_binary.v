// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input logic [7:0] i,
    output logic [7:0] o
);
  /*verilator hier_block*/
  assign o = i + 8'd1;
endmodule

module t;
  logic [7:0] i = 8'd5;
  logic [7:0] o;
  sub u_sub (.*);
  initial begin
    #1;
    if (o !== 8'd6) $stop;
    i = 8'd9;
    #1;
    if (o !== 8'd10) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
