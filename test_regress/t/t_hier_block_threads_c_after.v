// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

import "DPI-C" function void c_set(input int id, input int value);
import "DPI-C" function int c_get(input int id);

module sub (
    input logic clk,
    input int id,
    input int in
);
  /*verilator hier_block*/
  always @(posedge clk) c_set(id, in);
endmodule

module t (
    input clk
);
  localparam int BLOCKS = 100;
  int cyc = 0;
  int tick = 0;  // As 'cyc', but not an input of the blocks, which would order their evaluation
  int values[BLOCKS];

  for (genvar i = 0; i < BLOCKS; ++i) begin : g
    sub u_sub (
        .clk(clk),
        .id(i),
        .in(cyc)
    );
    // Triggered by a nonblocking assignment, so after what the block does at the edge
    always_comb values[i] = c_get(i) + tick;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    tick <= tick + 1;
    if (cyc > 0) for (int i = 0; i < BLOCKS; ++i) `checkh(values[i], 2 * cyc - 1);
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
