// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An immediate assertion in a clocked process, in the Active region, that never fails, and a
// concurrent assertion whose failure action finishes, after the Inactive region
module sub_both (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_ff @(posedge clk) begin
    q <= d;
    assert (d != 7'h7f);
  end
  assert property (@(posedge clk) d != 7'd9)
  else $finish;
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] q;
  int marker = 0;

  sub_both u_both (
      .clk(clk),
      .d(d),
      .q(q)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // The code after this #0 runs at the edge where the assertion fails, before its $finish
  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end

  final begin
    `checkd(marker, 4);
    $write("*-* All Finished *-*\n");
  end
endmodule
