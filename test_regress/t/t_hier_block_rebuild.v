// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  logic [127:0] w = 0;
endinterface

module blk (
    input clk,
    input [7:0] a,
    input [127:0] w,
    output [7:0] y,
    output p
);
  /*verilator hier_block*/
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd1;
  assign y = a ^ c;
  assign p = ^w;
endmodule

module t;
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] b = 0;
  wire [7:0] y;
  wire [7:0] z;
  wire py;
  wire pz;
  // Written through a virtual interface, so refused with -fhier-reuse and threads
  ifc i0 ();
  virtual ifc vi = i0;

  blk u (
      .clk,
      .a,
      .w(i0.w),
      .y,
      .p(py)
  );
  blk w (
      .clk,
      .a(b),
      .w('0),
      .y(z),
      .p(pz)
  );

`ifdef TEST_ERROR
  initial undefined_task();
`endif

  initial begin
    repeat (10) begin
      #1 clk = 1;
      #1 clk = 0;
      #1 a = a + 8'd2;
      vi.w = 128'd3;
    end
    #1 if (py || pz) $stop;
    $display("RESULT %h %h", y, z);
    $finish;
  end
endmodule
