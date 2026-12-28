// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Instances of hierarchical blocks whose inputs change by blocking assignments at the edge of
// their clock. The updates of the clocks and of the other inputs of one instance are ordered, so
// two threads do not evaluate it at once, and each run gives the same values.

module blk (
    input clk,
    input [7:0] a,
    input [7:0] b,
    output [7:0] y,
    output [7:0] z
);
  /*verilator hier_block*/
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd3 + b;
  assign y = a ^ b;
  assign z = c ^ a;
endmodule

// Its results are not reused, as C++ code may write the variable
module blk_public (
    input clk,
    input [7:0] a,
    output [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] pub  /*verilator public_flat_rw*/ = 0;
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd1;
  assign y = c ^ a ^ pub;
endmodule

module t;
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] r = 0;
  logic [7:0] f = 0;
  wire [7:0] y1, z1, y2, z2, y3;

  // Blocking assignments change the inputs at the edge of the clock
  blk u_blocking (
      .clk,
      .a,
      .b(r),
      .y(y1),
      .z(z1)
  );
  blk_public u_public (
      .clk,
      .a,
      .y(y3)
  );
  // Flops drive the inputs, which are after the update of the clock
  blk u_flop (
      .clk,
      .a(f),
      .b(f),
      .y(y2),
      .z(z2)
  );

  always @(posedge clk) begin
    a = a + 8'd7;
    if (a[3]) r = r + 8'd5;
  end
  always_ff @(posedge clk) f <= f + 8'd1;

  initial begin
    repeat (200) begin
      #1 clk = !clk;
      #1 $display("%h %h %h %h %h", y1, z1, y2, z2, y3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
