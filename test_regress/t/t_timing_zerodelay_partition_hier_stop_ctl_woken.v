// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An immediate assertion failure action in the Active region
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
  int seen;
  event ev;

  sub_assert u_assert (
      .clk(clk),
      .d(d),
      .seen(seen)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // Logic the code after this #0 wakes turns the assertions off, after the failure at that edge
  always @(posedge clk) begin
    #0 if (d == 7'd6) ->ev;
  end
  always @(ev) $assertoff;

  initial begin
    repeat (6) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    `checkd(seen, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
