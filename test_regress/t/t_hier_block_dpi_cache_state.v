// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block whose combinational logic keeps values from its previous evaluation, as
// latches, also run at every evaluation without input change detection, behaves as the same
// block instantiated directly

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define STATE_BODY \
  logic [6:0] q = 7'h9; \
  logic [6:0] lat = 7'h0; \
  logic [6:0] hold = 7'h0; \
  always_ff @(posedge clk) q <= q + x; \
  always @* if (en) lat = x ^ q; else lat = lat; \
  always_latch if (!en) hold = lat + 7'h3; \
  assign y = lat ^ hold;
// verilog_format: on

module hblk (
    input clk,
    input en,
    input [6:0] x,
    output [6:0] y
);
  /*verilator hier_block*/
  // verilator lint_off UNOPTFLAT
  `STATE_BODY
  // verilator lint_on UNOPTFLAT
endmodule

module rblk (
    input clk,
    input en,
    input [6:0] x,
    output [6:0] y
);
  // verilator lint_off UNOPTFLAT
  `STATE_BODY
  // verilator lint_on UNOPTFLAT
endmodule

module t;
  logic clk = 0;
  logic en = 0;
  logic [6:0] x = 7'h2b;
  wire [6:0] hy, ry;
  hblk uh (
      .clk,
      .en,
      .x,
      .y(hy)
  );
  rblk ur (
      .clk,
      .en,
      .x,
      .y(ry)
  );
  initial begin
    repeat (50) begin
      #5 clk = 1;
      #1 `checkh(hy, ry);
      #2 en = x[0] ^ x[3];
      #1 `checkh(hy, ry);
      if (x[1]) x = {x[5:0], x[6] ^ x[5]};
      #1 clk = 0;
      `checkh(hy, ry);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
