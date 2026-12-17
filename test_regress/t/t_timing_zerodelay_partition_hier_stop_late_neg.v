// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish from an assertion failure action, after the Inactive region, and output before it
module sub_disp (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always_ff @(posedge clk) if (d == 7'd30) $display("d=%0d", d);
  assert property (@(posedge clk) d != 7'd100)
  else $finish;
endmodule

// A $finish clocked by what both a nonblocking assignment and an input change
module sub_mix (
    input logic clk,
    input logic en,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic q = 1'b0;
  always_ff @(posedge clk) q <= ~q;
  wire m = q & en;
  always @(posedge m) if (d == 7'd100) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic en = 1'b1;
  logic [6:0] d = 7'd0;

  sub_disp u_disp (
      .clk(clk),
      .d(d)
  );
  sub_mix u_mix (
      .clk(clk),
      .en(en),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  initial begin
    repeat (12) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
