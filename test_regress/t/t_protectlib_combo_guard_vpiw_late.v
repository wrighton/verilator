// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input [7:0] in,
    output [7:0] o
);
  // Changes at a clock edge only in one cycle, but its value is an input of the block
  logic [7:0] h = 8'h0;
  logic [3:0] cyc = 4'h0;
  always_ff @(posedge clk) begin
    cyc <= cyc + 4'h1;
    h <= {4'h0, cyc[3], 3'h0};
  end
  real r;
  sub u (
      .clk,
      .in(in ^ h),
      .o,
      .r
  );
endmodule

module sub (
    input clk,
    input [7:0] in,
    output [7:0] o,
    output real r
);
  /*verilator hier_block*/
  import "DPI-C" context function void dpii_write(input int value);
  // The import writes this through the VPI, while this block is evaluated
  logic [7:0] st  /*verilator public_flat_rw*/ = 8'h10;
  logic [7:0] cnt = 8'h0;
  always_ff @(posedge clk) begin
    cnt <= cnt + 8'h3;
    dpii_write(int'(cnt));
  end
  assign o = st ^ in;
  // A real output keeps the outputs from being cached by the caller
  assign r = 0.0;
endmodule
