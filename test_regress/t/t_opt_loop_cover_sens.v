// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// By IEEE 1800-2023 9.2.2.2.1 a process runs when anything it reads changes, also a value that
// is always overwritten
module t;
  logic [70:0] d = 1;
  logic [70:0] w = 1;
  logic [70:0] x;
  always_comb begin
    x = w;
    for (int i = 0; i < 71; ++i) x[i] = d[i];
    $display("[%0t] ran %x", $time, x);
  end
  initial begin
    #2 w = 2;
    #2 w = 3;
    #2;
    if (x !== d) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
