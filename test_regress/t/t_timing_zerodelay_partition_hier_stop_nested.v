// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish clocked by an input, in the Active region
module sub_inner (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always_ff @(posedge clk) if (d == 7'd9) $finish;
endmodule

// A library containing it
module sub_outer (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  sub_inner u_inner (
      .clk(clk),
      .d(d)
  );
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  int marker = 0;

  sub_outer u_outer (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The $finish at the edge where d is 9 drops the code after this #0
  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 3);
    $write("*-* All Finished *-*\n");
  end
endmodule
