// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish sensitive to an edge of an expression of inputs
module sub_gate (
    input logic clk,
    input logic en,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always @(posedge (clk & en)) if (d == 7'd100) $finish;
endmodule

// A $finish sensitive to an edge of an expression reading the time
module sub_time (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always @(posedge (clk & ($time > 4))) if (d == 7'd100) $finish;
endmodule

// A $finish sensitive to an edge of an expression reading a random number
module sub_rand (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always @(posedge (clk & 1'($urandom()))) if (d == 7'd100) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic en = 1'b1;
  logic [6:0] d = 7'd0;

  sub_gate u_gate (
      .clk(clk),
      .en(en),
      .d(d)
  );
  sub_time u_time (
      .clk(clk),
      .d(d)
  );
  sub_rand u_rand (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  initial begin
    repeat (8) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
