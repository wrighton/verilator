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
    input int in,
    output int out
);
  /*verilator hier_block*/
  always @(posedge clk) begin
    c_set(id, in);
    out <= in;
  end
  always_comb c_set(id + 1, out);
endmodule

// Only prints, so is not ordered
module printer (
    input logic clk,
    input int in
);
  /*verilator hier_block*/
  always @(posedge clk) if (in == 5) $write("in 5\n");
endmodule

module t (
    input clk
);
  localparam int SUBS = 2;
  int cyc = 0;
  int outs[SUBS];
  int at_edge[SUBS];
  int after_nba[SUBS];

  for (genvar i = 0; i < SUBS; ++i) begin : g
    sub u_sub (
        .clk(clk),
        .id(2 * i),
        .in(cyc),
        .out(outs[i])
    );
    // In the Active region, before what the nonblocking assignment of the block triggers
    always @(posedge clk) at_edge[i] <= c_get(2 * i + 1);
    // Triggered by a nonblocking assignment, after what the block does at the edge
    always_comb after_nba[i] = c_get(2 * i) + cyc;
  end

  printer u_printer (
      .clk(clk),
      .in(cyc)
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc > 1) begin
      for (int i = 0; i < SUBS; ++i) begin
        `checkh(at_edge[i], cyc - 2);
        `checkh(after_nba[i], 2 * cyc - 1);
      end
    end
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
