// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A $finish in a clocked process, in the Active region, and a concurrent assertion whose
// failure action finishes, after the Inactive region
module sub_mixed (
    input logic clk,
    input logic [6:0] d
);
  /*verilator hier_block*/
  always_ff @(posedge clk) if (d == 7'd12) $finish;
  assert property (@(posedge clk) d != 7'd6)
  else begin
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  int marker = 0;

  sub_mixed u_mixed (
      .clk(clk),
      .d(d)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // Nothing reads what the code after this #0 writes
  always @(posedge clk) begin
    #0 marker = marker + 1;
  end

  initial forever begin
    #1 clk = 1'b1;
    #1 clk = 1'b0;
  end
endmodule
