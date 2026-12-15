// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constant is propagated into an array method 'with' clause without side effects
module t;
  int q[$];
  int r;
  int k;
  initial begin
    q = '{1, 2, 3, 2};
    k = 2;
    r = q.sum with (int'(item == k));
    `checkd(r, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
