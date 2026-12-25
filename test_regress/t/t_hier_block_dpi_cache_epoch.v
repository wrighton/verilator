// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An input of a hierarchical block written at its clock edge and restored before the next
// evaluation: the block's outputs follow the restored input, as when instantiated directly

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

module blk (
    input clk,
    input [6:0] x,
    output [6:0] y,
    output logic [6:0] q = 7'h3
);
  /*verilator hier_block*/
  always_ff @(posedge clk) q <= q + 7'h5;
  assign y = x + q;
endmodule

module t;
  logic clk = 0;
  logic [6:0] x = 0;
  logic [6:0] base = 7'h11;
  logic glitch = 0;
  int edges = 0;
  wire [6:0] y;
  wire [6:0] q;
  blk u (
      .clk,
      .x,
      .y,
      .q
  );
  // While glitch is set, x takes another value for the clock update only
  always @(posedge clk) if (glitch) x = base ^ 7'h55;
  always @(posedge clk) x <= base;
  initial begin
    repeat (12) begin
      #5 clk = 1;
      ++edges;
      #1 `checkh(q, 7'(3 + 5 * edges));
      `checkh(y, x + q);
      #4 clk = 0;
      // The restored value equals the one before the edge whenever glitch is set
      glitch = !glitch;
      if (!glitch) base = {base[5:0], base[6] ^ base[5]};
    end
    // An input that stays: the block's results may be reused across clock updates
    glitch = 0;
    repeat (6) begin
      #5 clk = 1;
      ++edges;
      #1 `checkh(q, 7'(3 + 5 * edges));
      `checkh(y, x + q);
      #4 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
