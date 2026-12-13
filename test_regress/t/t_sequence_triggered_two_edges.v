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
    input a,
    input poke
);

  sequence s;
    @(posedge clk) a;
  endsequence

  // The host raises clk twice in one time step and sets a between the edges. The sampled
  // value of a is the one from the start of the time step, so neither edge matches.
  always @(posedge poke) `checkd(s.triggered, 0);

endmodule
