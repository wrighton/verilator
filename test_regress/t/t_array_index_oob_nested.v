// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Deeply chained indices, each bounds-checked, procedural and continuous; the driver bounds the
// size of the generated code
module t;
  int a[8] = '{2, 9, 1, 4, 1, 7, 7, 7};
  int i = 5;
  wire [31:0] w = a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[i]]]]]]]]]]]]]]]]]];
  initial begin
    int r;
    r = a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[i]]]]]]]]]]]]]]]]]];
    `checkd(r, 7);
    #1;
    `checkd(w, 7);
    // Through element 1, which holds 9, out of range, which reads 0
    i = 0;
    r = a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[a[i]]]]]]]]]]]]]]]]]];
    `checkd(r, 1);
    #1;
    `checkd(w, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
