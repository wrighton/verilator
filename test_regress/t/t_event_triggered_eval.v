// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk,
    input poke
);

  event e;
  int cyc = 0;
  bit fired = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    fired = cyc % 3 == 1;
    if (fired) ->e;
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Raised by a later evaluation in the time step of the clock edge
  always @(posedge poke) `checkd(e.triggered, fired);

  // Lowered in a later time step
  always @(negedge poke) `checkd(e.triggered, 0);

endmodule
