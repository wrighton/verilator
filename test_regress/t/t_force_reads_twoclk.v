// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t;
  logic clkA = 0;
  logic clkB = 0;
  initial forever #10 clkA = ~clkA;
  initial begin
    #3;
    forever #10 clkB = ~clkB;
  end
  int cycA = 0;
  logic [7:0] a0 = 8'h01;
  logic [7:0] b = 8'h50;
  logic [7:0] drv = 8'h33;
  wire [7:0] w = drv;
  // Many continuous reads of all of 'w', which follow the value of the second force, changing only
  // on 'clkB'
  wire [7:0] r[40];
  for (genvar i = 0; i < 40; ++i) begin : g_r
    assign r[i] = w;
  end
  wire [7:0] y = w;
  always @(posedge clkA) begin
    cycA <= cycA + 1;
    a0 <= a0 + 1;
    if (cycA == 1) force w = a0;
    if (cycA == 3) force w = b;
    if (cycA == 12) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  always @(posedge clkB) b <= b + 1;
  always @(posedge clkB) begin
    #1;
    if (cycA >= 5) begin
      `checkh(y, b);
      `checkh(r[39], b);
    end
  end
endmodule
