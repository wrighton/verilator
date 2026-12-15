// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Defparams of one parameter in modules at different depths, in two files, whose order IEEE
// 1800-2023 23.10.1 leaves undefined, all of the same value

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module leaf;
  parameter int P = 0;
endmodule

module t;
  leaf x ();
  files_a a ();
  initial begin
    `checkd(x.P, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module files_b;
  files_c c ();
  defparam t.x.P = 1;
endmodule

module files_a;
  files_b b ();
  defparam t.x.P = 1;
endmodule
