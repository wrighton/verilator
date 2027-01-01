// DESCRIPTION: Verilator: Side effects of functions that call each other
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  int value;
endclass

module t;

  int odds[8];
  int calls;
  int first;
  Item item = new;
  bit always_true;

  function automatic bit even(int n);
    if (n == 0) return 1;
    return odd(n - 1);
  endfunction
  function automatic bit odd(int n);
    bit result;
    if (n == 0) return 0;
    result = even(n - 1);
    odds[n] = odds[n] + 1;
    return result;
  endfunction

  // Three functions, of which the last one has the side effect
  function automatic bit f0(int n);
    if (n == 0) return 1;
    return f1(n - 1);
  endfunction
  function automatic bit f1(int n);
    if (n == 0) return 1;
    return f2(n - 1);
  endfunction
  function automatic bit f2(int n);
    bit result;
    if (n == 0) return 1;
    result = f0(n - 1);
    calls = calls + 1;
    return result;
  endfunction

  // By a member of an object
  function automatic bit g0(int n);
    if (n == 0) return 1;
    return g1(n - 1);
  endfunction
  function automatic bit g1(int n);
    bit result;
    if (n == 0) return 1;
    result = g0(n - 1);
    item.value = item.value + 1;
    return result;
  endfunction

  // The side effect before the call
  function automatic bit h0(int n);
    if (n == 0) return 1;
    return h1(n - 1);
  endfunction
  function automatic bit h1(int n);
    if (n == 0) return 1;
    first = first + 1;
    return h0(n - 1);
  endfunction

  // The results don't matter, but the side effects do
  initial begin
    if (even(6));
    `checkd(odds[1], 1);
    `checkd(odds[3], 1);
    `checkd(odds[5], 1);
    always_true = f0(9) || 1'b1;
    `checkd(calls, 3);
    always_true = f1(9) || 1'b1;
    `checkd(calls, 6);
    always_true = f2(9) || 1'b1;
    `checkd(calls, 9);
    always_true = g0(4) || 1'b1;
    `checkd(item.value, 2);
    always_true = g1(4) || 1'b1;
    `checkd(item.value, 4);
    always_true = h0(4) || 1'b1;
    `checkd(first, 2);
    `checkd(even(6), 1'b1);
    `checkd(odds[1], 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
