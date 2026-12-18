// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input clk
);
endmodule

module t;
  logic clk_a = 0;
  logic clk_b = 0;
  int sum[2];

  // A process of a join_none fork in a generate block, capturing a local, waits on the clock
  // of an instance in its block by a hierarchical reference
  for (genvar i = 0; i < 2; ++i) begin : g
    sub u (.clk(i ? clk_b : clk_a));
    initial begin
      automatic int k = i + 10;
      fork
        forever @(posedge u.clk) sum[i] += k;
      join_none
    end
  end

  initial begin
    #1 clk_a = 1;
    #1 clk_b = 1;
    #1 clk_b = 0;
    #1 clk_b = 1;
    #1;
    `checkd(sum[0], 10);
    `checkd(sum[1], 22);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
