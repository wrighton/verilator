// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Triggers reading what the C++ harness writes: an input port, and a variable it forces and
// releases

module t (
    input [14:0] d
);
  int n_d = 0;
  always @(d + 15'd1)++n_d;

  logic [14:0] f  /*verilator forceable*/ = 0;
  int n_f = 0;
  always @(f + 15'd3)++n_f;

  final begin
    `checkd(n_d, 9);
    `checkd(n_f, 2);
    $write("*-* All Finished *-*\n");
  end
endmodule
