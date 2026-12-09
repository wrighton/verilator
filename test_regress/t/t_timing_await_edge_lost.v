// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process makes an edge of a clock and then awaits an edge of it, and the other processes
// sensitive to that clock see every edge, also when there are many of them, and none under a
// false condition

module t;
  // Rising edges, made by a process before it and a process it starts await a falling edge
  logic clk = 0;
  int n_clk_any = 0;
  int n_clk_pos = 0;
  always @(clk) n_clk_any = n_clk_any + 1;
  always @(posedge clk) n_clk_pos = n_clk_pos + 1;
  initial begin
    repeat (10) begin
      #5 clk = 1;
      fork
        @(negedge clk);
      join_none
      @(negedge clk);
    end
  end
  initial forever #10 clk = 0;

  // Many other processes on the rising edges, each under its own false condition
  logic [64:0] en = '0;
  // Written while running, so that the conditions are not constant
  initial #1 en = '0;
  int n_clk_en[65];
  for (genvar i = 0; i < 65; ++i) begin : g_en
    always @(posedge clk iff en[i]) n_clk_en[i] = n_clk_en[i] + 1;
  end

  initial begin
    #98;
    `checkd(n_clk_any, 19);
    `checkd(n_clk_pos, 10);
    for (int i = 0; i < 65; ++i) `checkd(n_clk_en[i], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
