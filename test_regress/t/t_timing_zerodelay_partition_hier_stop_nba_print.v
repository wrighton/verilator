// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish in a process its own nonblocking assignment triggers, after the Inactive region
module sub_fin (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic [6:0] q = 7'd0;
  always_ff @(posedge clk) q <= d;
  always @(q) if (q == 7'd9) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  int marker = 0;

  sub_fin u_fin (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The code after this #0 prints, and runs before the library's $finish
  always @(posedge clk) begin
    #0 marker = marker + 1;
    $display("[%0t] marker=%0d", $time, marker);
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 4);
    $write("*-* All Finished *-*\n");
  end
endmodule
