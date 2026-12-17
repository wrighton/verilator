// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A library that may end the time step in the Active region, and calls a DPI import from an
// assertion failure action, after the Inactive region
module sub_late (
    input logic clk
);
  /*verilator hier_block*/
  import "DPI-C" function void note_late();
  always @(negedge clk) $finish;
  assert property (@(posedge clk) 1'b0)
  else note_late();
endmodule

module t;
  import "DPI-C" function int read_notes();

  logic clk = 1'b0;
  logic x = 1'b0;
  int seen = -1;
  int marker = 0;

  sub_late u_late (.clk(clk));

  initial #1 clk = 1'b1;

  // The Active region reads before the assertion failure action runs
  always @(posedge clk) x = 1'b1;
  always @(posedge x) seen = read_notes();

  // Observed at the end, so the library ending the time step would be pinned
  always @(posedge clk) begin
    #0 marker = 1;
  end

  final begin
    `checkd(seen, 0);
    `checkd(marker, 1);
    `checkd(read_notes(), 1);
    $write("*-* All Finished *-*\n");
  end
endmodule
