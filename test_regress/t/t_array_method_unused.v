// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int a[1:2];
  int z[2];
  initial begin
    a = '{10, 20};
    z = '{10, 20};
    // Index locator methods in code removed as unreachable
    if (1'b0) $display("%0d", a.find_index with (item == 20) [0]);
    if (1'b0) $display("%0d", z.find_first_index with (item == 20) [0]);
    `checkh(a[2], 20);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
