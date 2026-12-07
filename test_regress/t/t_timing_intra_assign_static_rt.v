// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// An edge-sensitive process delaying the update of a nonblocking assignment by a delay not
// constant stays suspendable, updating at the delay evaluated when the assignment executes

module t;
  logic clk = 1'b0;
  logic [7:0] d = 8'd0;
  int rdly = 0;
  logic [7:0] q_rt;
  int t_rt[$];

  always #5 clk = ~clk;
  initial #1 rdly = 3;
  always @(posedge clk) q_rt <= #(rdly) d;
  always @(q_rt) t_rt.push_back(int'($time));

  initial begin
    #2 d = 8'd1;
    #10 d = 8'd2;
    #10 d = 8'd3;
    #20;
    `checkd(q_rt, 8'd3);
    `checkd(t_rt.size(), 3);
    foreach (t_rt[i]) `checkd(t_rt[i], 8 + 10 * i);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
