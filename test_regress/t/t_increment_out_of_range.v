// DESCRIPTION: Verilator: Value of '++' and '--' of an element out of range
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  int a[4];
  int q[$] = '{5, 6};
  bit [3:0] n[4];
  int i;
  int x;

  initial begin
    // The value is that assigned, which is not kept out of range
    i = 6;
    x = ++a[i];
    `checkd(x, 1);
    x = --q[i];
    `checkd(x, -1);
    x = a[i]++;
    `checkd(x, 0);
    foreach (a[j]) `checkd(a[j], 0);
    `checkd(q.size(), 2);

    i = 1;
    x = ++a[i];
    `checkd(x, 1);
    `checkd(a[1], 1);
    x = --q[i];
    `checkd(x, 5);
    `checkd(q[1], 5);

    // With the width of the element
    n[1] = 15;
    x = {28'd0, ++n[1]};
    `checkd(x, 0);
    `checkd(n[1], 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
