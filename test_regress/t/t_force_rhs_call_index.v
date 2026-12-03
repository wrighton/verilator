// DESCRIPTION: Verilator: force RHS element selected by a computed index
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A force selecting an element of an array by an index it computes with a call is evaluated
// again when that element or the index's inputs change (IEEE 1800-2023 10.6.2), not when
// another element is written. A force with several inputs has one trigger.

module t;
  int arr[64];
  int i = 3;
  int dst;
  int calls = 0;
  function automatic int f(int x);
    ++calls;
    return x;
  endfunction

  int b[8];
  int sum;
  int sum_calls = 0;
  function automatic int g(int x);
    ++sum_calls;
    return x + 1;
  endfunction

  initial begin
    arr[3] = 7;
    arr[4] = 3;
    #1;
    force dst = arr[f(i)];
    force sum = g(b[0]) + g(b[1]) + g(b[2]) + g(b[3]) + g(b[4]) + g(b[5]) + g(b[6]) + g(b[7]);
    #1;
    `checkd(dst, 7);
    `checkd(calls, 1);
    `checkd(sum, 8);
    `checkd(sum_calls, 8);
    // Other elements
    arr[0] = 1;
    arr[63] = 2;
    arr[4] = 4;
    #1;
    `checkd(calls, 1);
    // The selected element
    arr[3] = 9;
    #1;
    `checkd(dst, 9);
    `checkd(calls, 2);
    // The index's input, then the element at the old index
    i = 4;
    #1;
    `checkd(dst, 4);
    `checkd(calls, 3);
    arr[3] = 11;
    #1;
    `checkd(calls, 3);
    arr[4] = 12;
    #1;
    `checkd(dst, 12);
    `checkd(calls, 4);
    // An index out of range reads the default value (IEEE 1800-2023 7.4.6), so no element
    i = 100;
    #1;
    `checkd(dst, 0);
    `checkd(calls, 5);
    arr[100 % 64] = 5;
    #1;
    `checkd(calls, 5);
    // One of several inputs
    b[5] = 10;
    #1;
    `checkd(sum, 18);
    `checkd(sum_calls, 16);
    // Released forces are not evaluated
    release dst;
    release sum;
    i = 3;
    arr[3] = 1;
    b[0] = 1;
    #1;
    `checkd(calls, 5);
    `checkd(sum_calls, 16);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
