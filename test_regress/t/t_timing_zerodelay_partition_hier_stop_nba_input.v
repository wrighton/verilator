// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A $finish clocked by an input
module sub_fin (
    input logic go
);
  /*verilator hier_block*/
  always @(posedge go) $finish;
endmodule

module t;
  logic go;
  int marker = 0;

  sub_fin u_fin (.go(go));

  // The nonblocking assignment updates the input after the Inactive region, where the code
  // after the #0 runs
  initial go <= 1'b1;
  initial begin
    #0 marker = 1;
  end

  final begin
    `checkd(marker, 1);
    `checkd($time, 0);
    $write("*-* All Finished *-*\n");
  end
endmodule
