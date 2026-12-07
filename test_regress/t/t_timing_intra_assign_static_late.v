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

// A process delaying an update by a delay from another module, known to be constant only after the
// process is split, evaluates the value before the relay that its next statement triggers changes
// it (IEEE 1800-2023 9.4.5, 10.4.2)

module delay_src (
    output wire [7:0] dly
);
  wire [7:0] one = 8'd1;
  assign dly = one;
endmodule

module t;
  bit clk, armed;
  int src = 1;
  int q;
  wire [7:0] dly;
  delay_src u (.dly(dly));
  always @(posedge clk) begin
    q <= #(dly) src;
    armed = 1;
  end
  always @(posedge armed) src = 7;
  initial begin
    #1 clk = 1;
    #3;
    `checkd(q, 1);
    `checkd(src, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
