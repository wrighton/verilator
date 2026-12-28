// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical block whose combinational logic, run at every evaluation without input change
// detection, calls functions without effects behaves as the same block instantiated directly

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define CALL_BODY \
  logic [6:0] q = 7'h9; \
  function automatic logic [6:0] mix(input logic [6:0] v, input logic [6:0] w); \
    /*verilator no_inline_task*/ \
    logic [6:0] r = v; \
    for (int i = 0; i < 3; i++) r = {r[5:0], r[6] ^ w[i]}; \
    return r; \
  endfunction \
  function automatic logic [6:0] fold(input logic [6:0] v, input logic [6:0] w); \
    /*verilator no_inline_task*/ \
    return v[0] ? mix(v, w) : v ^ w; \
  endfunction \
  always_ff @(posedge clk) q <= q + x; \
  assign y = fold(x, q) ^ mix(q, x);
// verilog_format: on

module hblk (
    input clk,
    input [6:0] x,
    output [6:0] y
);
  /*verilator hier_block*/
  `CALL_BODY
endmodule

module rblk (
    input clk,
    input [6:0] x,
    output [6:0] y
);
  `CALL_BODY
endmodule

module t;
  logic clk = 0;
  logic [6:0] x = 7'h2b;
  wire [6:0] hy, ry;
  hblk uh (
      .clk,
      .x,
      .y(hy)
  );
  rblk ur (
      .clk,
      .x,
      .y(ry)
  );
  initial begin
    repeat (50) begin
      #5 clk = 1;
      #1 `checkh(hy, ry);
      #2 if (x[1]) x <= {x[5:0], x[6] ^ x[5]};
      #1 `checkh(hy, ry);
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
