// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block whose process waits on the clock a random number of times gives the
// outputs of the same block instantiated directly

// verilog_format: off
`define SKIP_BODY \
  logic [6:0] cnt = 0; \
  logic [6:0] seen; \
  int skips = 0; \
  initial if ($test$plusargs("SKIP_EDGES")) begin \
    while (1) begin \
      skips = $urandom_range(0, 3); \
      while (skips != 0) begin \
        @(posedge clk); \
        --skips; \
      end \
      @(posedge clk); \
      cnt <= cnt + x; \
    end \
  end \
  always_comb seen = cnt ^ x; \
  assign y = seen;
// verilog_format: on
module hblk (
    input clk,
    input [6:0] x,
    output [6:0] y
);
  /*verilator hier_block*/
  `SKIP_BODY
endmodule
module t;
  logic clk = 0;
  logic [6:0] x = 7'h2b;
  wire [6:0] y;
  logic [6:0] z = 0;
  hblk u (.clk, .x, .y);
  initial begin
    repeat (60) begin
      #5 clk = 1;
      #1 $display("V %0d %0d", $time, y);
      #2 z <= z + 1;
      #1 $display("W %0d %0d", $time, y);
      if (z[0]) x <= {x[5:0], x[6] ^ x[5]};
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
