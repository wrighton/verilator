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

// Nonblocking assignments with intra-assignment delays in many instances of a module, each
// updating its target to the data sampled at the clock edge, whether or not the value changes

module flop (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  // verilator no_inline_module
  always @(posedge clk) q <= #1 d;
endmodule

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic [6:0] d = 7'd0;
  logic [6:0] d_prev = 7'd0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc % 3 == 0) d <= d + 7'd5;
    d_prev <= d;
  end
  logic [6:0] qs[100];
  for (genvar i = 0; i < 100; ++i) begin : g
    flop u (
        .clk(clk),
        .d(d ^ 7'(i)),
        .q(qs[i])
    );
    always @(negedge clk) if (cyc > 1) `checkh(qs[i], d_prev ^ 7'(i));
  end
  always @(posedge clk) begin
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
