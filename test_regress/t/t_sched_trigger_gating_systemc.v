// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A trigger reading a variable C++ code of a `systemc_interface section writes, called from the
// harness

module t (
    input clk
);
  int x = 0;
  int n_x = 0;
  always @(x + 7) ++n_x;

  final begin
    `checkd(n_x, 4);
    $write("*-* All Finished *-*\n");
  end

// verilator lint_off DEPRECATED
`systemc_interface
  void poke(int v) { __PVT__x = v; }
`verilog
endmodule
