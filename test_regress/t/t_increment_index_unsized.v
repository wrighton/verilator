// DESCRIPTION: Verilator: Index of a compound assignment with a call and an unsized number
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  int calls;

  function automatic bit [2:0] f(input bit [2:0] n);
    calls++;
    return n;
  endfunction

  bit [2:0] i;
  int a[16];
  int q[$];
  bit [2:0] idx[$];
  int m[longint];
  int x;

  // A variable with the type of an unsized number
  type (i + 2) s;
  type (5) five = -5;

  initial begin
    i = 7;
    s = 9;
    `checkd(s, 9);
    `checkd($bits(s), 32);
    `checkd(five, -5);

    // An index is evaluated once, with the width it has in the select
    a[f(i) + 2] += 5;
    `checkd(a[9], 5);
    a[f(i) + 2]++;
    `checkd(a[9], 6);
    x = ++a[f(1) * 2];
    `checkd(x, 1);
    `checkd(a[2], 1);
    `checkd(calls, 3);
    a[i == 7 ? f(3) + 1 : 2] -= 1;
    `checkd(a[4], -1);
    `checkd(calls, 4);

    q = '{1, 2, 3};
    x = 3;
    ++q[x == q.size() ? 2 : 0];
    `checkd(q[2], 4);
    idx = '{3, 6};
    a[idx.pop_front() + 2] ^= 7;
    `checkd(a[5], 7);
    `checkd(idx.size(), 1);

    // The index of an associative array has at least the width of its key
    m[f(0) - 2] += 1;
    `checkd(m.exists(-2), 1);
    `checkd(m.size(), 1);
    `checkd(calls, 5);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
