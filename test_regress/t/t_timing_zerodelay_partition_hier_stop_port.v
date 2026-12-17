// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub_fin (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always_ff @(posedge clk) if (d == 7'd9) $finish;
endmodule

module t (
    output int marker
);
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;

  sub_fin u_fin (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The $finish in the Active region at the edge where d is 9 drops the code after this #0,
  // which C code observes after the run through the top level port
  initial marker = 0;
  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end
endmodule
