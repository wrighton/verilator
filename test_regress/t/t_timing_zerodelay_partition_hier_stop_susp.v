// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish clocked by a clock gated by what suspendable code writes, which an input does not
// alone derive
module sub_fin (
    input logic clk,
    input logic in
);
  /*verilator hier_block*/
  logic en = 1'b0;
  initial begin
    @(posedge in);
    en = 1'b1;
  end
  wire gclk = clk & en;
  always @(posedge gclk) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic in = 1'b0;
  int marker = 0;

  sub_fin u_fin (
      .clk(clk),
      .in(in)
  );

  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial #2 in = 1'b1;

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 1);
    $write("*-* All Finished *-*\n");
  end
endmodule
