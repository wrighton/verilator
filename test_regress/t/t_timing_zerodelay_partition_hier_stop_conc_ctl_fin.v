// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish from a concurrent assertion failure action whose attempt started at the clock edge,
// before the caller's code after a #0 turns the assertions off: the attempt is not affected
// (IEEE 1800-2023 20.11), so the simulation ends at that edge, as in the flat model
module sub_fin (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  assert property (@(posedge clk) d != 7'd6)
  else $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;

  sub_fin u_fin (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  always @(posedge clk) begin
    #0;
    if (d == 7'd6) $assertoff;
  end

  initial begin
    repeat (8) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    $finish;
  end

  final begin
    `checkd($time, 5);
    $write("*-* All Finished *-*\n");
  end
endmodule
