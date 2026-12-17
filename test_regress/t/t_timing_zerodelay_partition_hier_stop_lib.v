// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_fin (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_ff @(posedge clk) begin
    q <= d;
    if (d == 7'd9) $finish;
  end
endmodule

// A library counting the edges of its input, which its own final block checks
module sub_count (
    input logic x
);
  /*verilator hier_block*/
  int count = 0;
  always @(posedge x) count <= count + 1;
  final begin
    `checkd(count, 3);
    $write("*-* All Finished *-*\n");
  end
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] q;
  logic x = 1'b0;

  sub_fin u_fin (
      .clk(clk),
      .d(d),
      .q(q)
  );
  sub_count u_count (.x(x));

  always_ff @(posedge clk) d <= d + 7'd3;

  // The $finish in the Active region at the edge where d is 9 drops the code after this #0,
  // so the library it would evaluate counts 3 edges
  always @(posedge clk) begin
    #0 x = 1'b1;
  end
  always @(negedge clk) x = 1'b0;

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end
endmodule
