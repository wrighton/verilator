// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A library ending the time step after the Inactive region, from a process a nonblocking
// assignment triggers
module sub_src (
    input logic clk,
    output logic d
);
  /*verilator hier_block*/
  logic q = 1'b0;
  assign d = ~clk;
  always_ff @(posedge clk) q <= 1'b1;
  always @(q) if (q) $finish;
endmodule

// A library that may end the time step in the Active region, fed by the one above
module sub_sink (
    input logic clk,
    input logic d
);
  /*verilator hier_block*/
  always @(negedge clk) if (d) $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic d;
  int marker = 0;

  sub_src u_src (
      .clk(clk),
      .d(d)
  );
  sub_sink u_sink (
      .clk(clk),
      .d(d)
  );

  initial #1 clk = 1'b1;

  // The code after this #0 runs before the $finish at the rising edge
  always @(posedge clk) begin
    #0 marker = 1;
  end

  final begin
    `checkd(marker, 1);
    $write("*-* All Finished *-*\n");
  end
endmodule
