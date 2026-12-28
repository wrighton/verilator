// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A block the model using it may not reuse the results of, as a process waits, which guards its
// evaluations itself. Its combinational logic reads a 'real'.

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

module sub (
    input clk,
    input [7:0] a,
    output logic [7:0] y,
    output [7:0] z
);
  /*verilator hier_block*/
  real r = 0;
  logic [7:0] k = 0;
  always @(posedge clk) r = r + 1.5;
  always_comb y = (r > 6.0) ? a : ~a;
  initial
    forever begin
      @(posedge clk);
      k <= k + a;
    end
  assign z = k ^ a;
endmodule

module t;
  logic clk = 0;
  logic [7:0] a = 1;
  wire [7:0] y;
  wire [7:0] z;
  logic [7:0] sum = 0;

  sub u (
      .clk,
      .a,
      .y,
      .z
  );

  initial begin
    for (int i = 0; i < 10; ++i) begin
      #1 clk = 1;
      sum = sum + a;
      #1 clk = 0;
      #1 a <= a + 8'd3;
      #1;
      `checkh(y, (i >= 4) ? a : ~a);
      `checkh(z, sum ^ a);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
