// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish in the Active region, and output in a process its own nonblocking assignment
// triggers, which does not run
module sub_fin (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  logic q = 1'b0;
  always_ff @(posedge clk) if (d == 7'd9) $finish;
  always_ff @(posedge clk) q <= 1'b1;
  always @(negedge q) $display("not reached");
endmodule

// An immediate assertion failure action in the Active region, before the caller's code after a
// #0 turns the assertions off
module sub_assert (
    input logic clk,
    input logic [6:0] d,
    output int seen
);
  /*verilator hier_block*/
  int cnt = 0;
  assign seen = cnt;
  always_ff @(posedge clk) assert (d != 7'd6) else cnt = cnt + 1;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  int marker = 0;
  int seen;

  sub_fin u_fin (
      .clk(clk),
      .d(d)
  );
  sub_assert u_assert (
      .clk(clk),
      .d(d),
      .seen(seen)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The $finish at the edge where d is 9 drops the code after this #0
  always @(posedge clk) begin
    #0 marker = marker + 1;
    if (d == 7'd6) $assertoff;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 3);
    `checkd(seen, 1);
    $write("*-* All Finished *-*\n");
  end
endmodule
