// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%0x exp='h%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// A nonblocking assignment with an intra-assignment delay updating its target, in a design whose
// C++ code may write it

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic [6:0] d = 7'd0;
  logic [6:0] d_prev = 7'd0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc % 4 == 0) d <= d + 7'd3;
    d_prev <= d;
  end
  logic [6:0] q = 7'd0;
  always @(posedge clk) q <= #1 d;
  always @(negedge clk) begin
    if (cyc > 1) `checkh(q, d_prev);
    if (cyc == 20) begin
`ifdef VERILATOR
      $c("// User code");
`endif
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
