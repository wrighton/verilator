// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block whose outputs depend on processes waiting on its clock and inputs
// behaves as the same block instantiated directly

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define WAITS_BODY \
  logic [6:0] cnt = 7'h3; \
  logic [6:0] held = 7'h0; \
  logic [6:0] stepped = 7'h1; \
  initial forever begin \
    @(posedge clk); \
    cnt <= cnt + 7'h5; \
  end \
  initial forever begin \
    wait (go); \
    held <= x; \
    @(posedge clk); \
  end \
  initial forever begin \
    repeat (3) @(posedge clk); \
    stepped <= stepped ^ x; \
  end \
  assign y = x + cnt; \
  assign z = held ^ stepped;
// verilog_format: on

module hblk (
    input clk,
    input go,
    input [6:0] x,
    output [6:0] y,
    output [6:0] z
);
  /*verilator hier_block*/
  `WAITS_BODY
endmodule

module rblk (
    input clk,
    input go,
    input [6:0] x,
    output [6:0] y,
    output [6:0] z
);
  `WAITS_BODY
endmodule

module t;
  logic clk = 0;
  logic go = 0;
  logic [6:0] x = 7'h11;
  wire [6:0] hy, hz, ry, rz;
  hblk uh (
      .clk,
      .go,
      .x,
      .y(hy),
      .z(hz)
  );
  rblk ur (
      .clk,
      .go,
      .x,
      .y(ry),
      .z(rz)
  );
  initial begin
    repeat (40) begin
      #5 clk = 1;
      #1 `checkh(hy, ry);
      `checkh(hz, rz);
      #2 if (x[0]) x = {x[5:0], x[6] ^ x[5]};
      go = x[1];
      #1 `checkh(hy, ry);
      `checkh(hz, rz);
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
