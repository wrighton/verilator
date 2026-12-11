// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// A pending update of a nonblocking assignment with an intra-assignment delay is an event of the
// time slot it is due in, also if it does not change its target: simulation ends after the last,
// also where the process scheduling it suspends after scheduling it

module t;
  logic clk = 1'b0;
  logic [4:0] d = 5'd0;
  logic [4:0] q = 5'd0;
  always @(posedge clk) q <= #10 d;
  logic [4:0] r = 5'd0;
  always @(negedge clk) begin
    r <= #20 d;
    #1;
  end
  initial begin
    d = 5'd21;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    #1 clk = 1'b1;
    #1 clk = 1'b0;
    #2 clk = 1'b1;
  end
  final begin
    `checkd($time, 24);
    `checkd(q, 21);
    `checkd(r, 21);
    $write("*-* All Finished *-*\n");
  end
endmodule
