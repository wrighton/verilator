// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  logic [7:0] f = 0;
  logic [127:0] w = 0;
endinterface

`ifndef TEST_TOP
module wide (
    input clk,
    input [127:0] a,
    output [127:0] y
);
  /*verilator hier_block*/
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd1;
  assign y = a ^ {16{c}};
endmodule

module narrow (
    input clk,
    input [7:0] a,
    output [7:0] y
);
  /*verilator hier_block*/
  logic [7:0] c = 0;
  always_ff @(posedge clk) c <= c + 8'd1;
  assign y = a ^ c;
endmodule
`endif

`ifndef TEST_LIB
module t;
  logic clk = 0;
  ifc i0 ();
  virtual ifc vi = i0;
  wire [127:0] yw;
  wire [7:0] yn;

  wide u_wide (
      .clk,
      .a(i0.w),
      .y(yw)
  );
  narrow u_narrow (
      .clk,
      .a(i0.f),
      .y(yn)
  );

  always @(posedge clk) begin
    vi.w <= {vi.w[126:0], !vi.w[127]};
    vi.f <= vi.f + 8'd1;
  end

  initial begin
    repeat (40) #1 clk = !clk;
    $display("%h %h", yw, yn);
    $finish;
  end
endmodule
`endif
