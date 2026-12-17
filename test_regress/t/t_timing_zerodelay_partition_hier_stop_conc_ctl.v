// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A concurrent assertion whose attempts start at a clock edge before the caller's code after a #0
// changes the assertion controls: $assertoff does not affect the attempt already executing, and
// $asserton does not start one at that edge (IEEE 1800-2023 20.11), as the flat model counts
module sub_conc (
    input logic clk,
    output int cnt
);
  /*verilator hier_block*/
  int n = 0;
  assign cnt = n;
  assert property (@(posedge clk) 1'b0)
  else n = n + 1;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  int cnt;

  sub_conc u_conc (
      .clk(clk),
      .cnt(cnt)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // Off at the third edge, on again at the fifth, after a #0
  always @(posedge clk) begin
    #0;
    if (d == 7'd6) $assertoff;
    if (d == 7'd12) $asserton;
  end

  // Edges are at 1, 3, 5, ...: three failures counted by time 6, none more by time 10
  initial begin
    #6 `checkd(cnt, 3);
    #4 `checkd(cnt, 3);
  end

  initial begin
    repeat (8) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    $finish;
  end

  final begin
    `checkd(cnt, 6);
    $write("*-* All Finished *-*\n");
  end
endmodule
